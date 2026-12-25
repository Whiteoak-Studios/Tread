--[[
    The changes the game and the server hand anti-ESP: a slot's team, a
    body moved and a viewer gone, each held while a relay round is out and
    made in arrival order at its release
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Constants)
local Cover = require(script.Parent.Cover)
local Heaps = require(script.Parent.Heaps)
local Pairs = require(script.Parent.Pairs)
local Relay = require(script.Parent.Parent.Relay)
local Slots = require(script.Parent.Parent.Slots)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.AntiEsp)

local SLOTS: number = Constants.SLOTS
local NONE: number = Store.NONE
local DUE_NOW: number = Store.DUE_NOW

type Key = Types.Key
type Queue = Types.Queue
type Sight = Types.Sight

local TeamValues: buffer = Store.teamValues
local TeamLives: buffer = Store.teamLives
local SightOf: { [Key]: number } = Store.sightOf
local Sights: { Sight } = Store.sights
local FreeSights: { number } = Store.freeSights
local Held: { () -> () } = Store.held
local NowQueue: Queue = Store.nowQueue

local schedule: (pair: number, queue: Queue, time: number) -> () = Heaps.schedule
local release: (pair: number) -> () = Pairs.release

local Changes = {}
local Assigned: { [number]: number } = {}

-- Read by the relay before dispatch and again before it applies any worker output.
function Changes.revision(): number
	return Store.authorization
end

Changes.occlusionChanged = Cover.changed

-- Gives a slot's life of a generation a team, nil for none
local function giveTeam(slot: number, team: number?, generation: number)
	-- The next ask finds its viewer's team afresh
	Store.asker = nil

	if team == nil then
		buffer.writeu8(TeamLives, slot, 0)

		return
	end

	buffer.writef64(TeamValues, slot * 8, team)
	buffer.writeu8(TeamLives, slot, generation + 1)
end

--[[
    Gives a slot's current life a team, nil for none. Two players carrying
    the same team are never hidden from each other, and a new life of the
    slot starts with none. Inside a hold it runs at the release, for the
    life the slot had at the call
--]]

function Changes.setTeam(slot: number, team: number?)
	if not Store.started then
		error("AntiEsp.setTeam ran before AntiEsp.start", 2)
	elseif not Slots.valid(slot) then
		error(`AntiEsp.setTeam takes one of the slot table's slots, not {slot}`, 2)
	elseif team ~= nil and (type(team) ~= "number" or team ~= team) then
		error(`AntiEsp.setTeam takes a team as a number or nil, not {team}`, 2)
	end

	local generation: number = Slots.get(slot)

	-- Adding a teammate can only grant access. A reassignment or removal can revoke it.
	-- Also see assignments still waiting for release, including grant and revoke in one hold.
	local previous: number? = Assigned[slot]
	if previous == nil and buffer.readu8(TeamLives, slot) == generation + 1 then
		previous = buffer.readf64(TeamValues, slot * 8)
	end
	if previous ~= nil and team ~= previous then
		Store.authorization += 1
	end

	if Store.holding then
		Assigned[slot] = team
		table.insert(Held, function ()
			giveTeam(slot, team, generation)
		end)
	else
		giveTeam(slot, team, generation)
	end
end

-- Makes every pair a slot is in due now, and finds its own viewer's eye again
local function due(slot: number)
	for _, sight: Sight in Sights do
		if not sight.live then
			continue
		end

		local targets: buffer = sight.targets
		local pair: number = buffer.readu32(targets, slot * 4)
		if pair ~= NONE then
			schedule(pair, NowQueue, DUE_NOW)
		end

		if sight.viewer.slot == slot then
			sight.clearedFor = nil

			for target: number = 0, SLOTS - 1 do
				local own: number = buffer.readu32(targets, target * 4)
				if own ~= NONE then
					schedule(own, NowQueue, DUE_NOW)
				end
			end
		end
	end
end

--[[
    Makes every pair a slot is in due now, as each viewer's target and as
    the viewer whose own character it is, whose kept eye is found again,
    for a teleport's landing or a sleeper's move. Inside a hold it runs at
    the release
--]]

function Changes.moved(slot: number)
	if not Store.started then
		error("AntiEsp.moved ran before AntiEsp.start", 2)
	elseif not Slots.valid(slot) then
		error(`AntiEsp.moved takes one of the slot table's slots, not {slot}`, 2)
	end

	Store.authorization += 1
	if Store.holding then
		table.insert(Held, function ()
			due(slot)
		end)
	else
		due(slot)
	end
end

-- A player's relay view survives respawn. Recheck its known pairs from the
-- new eye on the very next slice, without carrying an old clear or hold.
local function restart(viewer: Relay.Viewer)
	local index: number? = SightOf[viewer.key]
	if not index then
		return
	end

	local sight: Sight = Sights[index]
	sight.viewer = viewer
	sight.clearedFor = nil
	sight.slice = 0
	Store.asker = nil
	for target: number = 0, SLOTS - 1 do
		local pair: number = buffer.readu32(sight.targets, target * 4)
		if pair == NONE then
			continue
		end
		if target == viewer.slot or Store.bodies[target] == nil then
			release(pair)
		else
			Pairs.fresh(pair, Store.lifetime[target + 1], Store.kindOf[target + 1] == Store.LYING)
		end
	end
end

function Changes.enlist(viewer: Relay.Viewer)
	-- The slot callback already advanced authorization synchronously.
	if Store.holding then
		table.insert(Held, function ()
			restart(viewer)
		end)
	else
		restart(viewer)
	end
end

-- Forgets a viewer and every pair it held, if anti-ESP was ever asked about it
local function forget(key: Key)
	local index: number? = SightOf[key]
	if index == nil then
		return
	end

	local sight: Sight = Sights[index]
	for target: number = 0, SLOTS - 1 do
		local pair: number = buffer.readu32(sight.targets, target * 4)
		if pair ~= NONE then
			release(pair)
		end
	end

	Store.asker = nil
	sight.live = false
	SightOf[key] = nil
	table.insert(FreeSights, index)
end

--[[
    Forgets a viewer that left and every pair it held. One anti-ESP was
    never asked about leaves nothing to forget. Inside a hold it runs at the
    release, so the round's asks about the viewer are forgotten with it
--]]

function Changes.leave(key: Key)
	if not Store.started then
		error("AntiEsp.leave ran before AntiEsp.start", 2)
	elseif key == nil then
		error("AntiEsp.leave takes the player or bot that left, not nil", 2)
	end

	Store.authorization += 1
	if Store.holding then
		table.insert(Held, function ()
			forget(key)
		end)
	else
		forget(key)
	end
end

--[[
    Holds every change to anti-ESP's state while a relay round is out, the
    game's, the server's and the slot table's, until AntiEsp.release. Asks
    still run inside it, and a slice is refused
--]]

function Changes.hold()
	if not Store.started then
		error("AntiEsp.hold ran before AntiEsp.start", 2)
	elseif Store.holding then
		error("AntiEsp.hold ran while its last hold was still out", 2)
	end

	Store.holding = true
end

--[[
    Ends the hold, making each change held since it in the order it came,
    as each would have run once the round's asks were done
--]]

function Changes.release()
	if not Store.holding then
		error("AntiEsp.release ran with no hold out", 2)
	end

	Store.holding = false

	for _, change: () -> () in Held do
		change()
	end

	table.clear(Held)
	table.clear(Assigned)
end

return Changes
