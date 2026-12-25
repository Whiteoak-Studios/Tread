--[[
    The relay's asks of anti-ESP: whether a slot is hidden from a viewer,
    the marks a worker hands in for quiet asks, and the slots of a viewer
    the relay's budget leaves out of a run
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Constants)
local Heaps = require(script.Parent.Heaps)
local Pairs = require(script.Parent.Pairs)
local Relay = require(script.Parent.Parent.Relay)
local Slots = require(script.Parent.Parent.Slots)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.AntiEsp)

local SLOTS: number = Constants.SLOTS
local NONE: number = Store.NONE
local DUE_NOW: number = Store.DUE_NOW
local PLAYER: number = Store.PLAYER
local LYING: number = Store.LYING
local NPC: number = Store.NPC
local FAIL_OPEN: number = Store.FAIL_OPEN
local HIDDEN: number = Store.HIDDEN

type Key = Types.Key
type Queue = Types.Queue
type Sight = Types.Sight
type State = State.State
type Viewer = Relay.Viewer

local KindOf: { number } = Store.kindOf
local LifeOf: { number } = Store.lifeOf
local TeamValues: buffer = Store.teamValues
local TeamLives: buffer = Store.teamLives
local SightOf: { [Key]: number } = Store.sightOf
local Sights: { Sight } = Store.sights
local FreeSights: { number } = Store.freeSights
local PairLives: { number } = Store.pairLives
local PairLying: { boolean } = Store.pairLying
local PairVerdicts: { number } = Store.pairVerdicts
local PairChecked: { number } = Store.pairChecked
local PairAsked: { number } = Store.pairAsked
local NowQueue: Queue = Store.nowQueue

-- What the asks about the viewer the relay is asking about read, found once a viewer a run
local AskerIndex: number = NONE
local AskerTargets: buffer = buffer.create(0)
local AskerTeam: number? = nil

local schedule: (pair: number, queue: Queue, time: number) -> () = Heaps.schedule
local place: (index: number, targets: buffer, slot: number, generation: number, lying: boolean) -> number = Pairs.place
local fresh: (pair: number, generation: number, lying: boolean) -> () = Pairs.fresh
local rekind: (pair: number, lying: boolean) -> () = Pairs.rekind

local Asks = {}

-- The team a slot's current life was given, nil for none
local function teamOf(slot: number, generation: number): number?
	if buffer.readu8(TeamLives, slot) ~= generation + 1 then
		return nil
	end

	return buffer.readf64(TeamValues, slot * 8)
end

-- A viewer's place in sights and what anti-ESP keeps for it, made or reused at its first ask
local function sightOf(viewer: Viewer): (number, Sight)
	local key: Key = viewer.key
	local index: number? = SightOf[key]
	if index ~= nil then
		local kept: Sight = Sights[index]
		kept.viewer = viewer

		return index, kept
	end

	local made: number = #Sights + 1
	local sight: Sight
	local reused: number? = table.remove(FreeSights)

	if reused ~= nil then
		made = reused
		sight = Sights[made]
		sight.viewer = viewer
		sight.live = true
		sight.slice = 0
		sight.groups = NONE
		sight.groupSlice = 0
		sight.margin = math.huge
		sight.dirty = false
	else
		sight = {
			viewer = viewer,
			live = true,
			targets = buffer.create(SLOTS * 4),
			slice = 0,
			eye = vector.zero,
			drift = vector.zero,
			stamp = 0,
			lookAhead = 0,
			cleared = vector.zero,
			clearedFor = nil :: State?,
			clearedTick = 0,
			clearedGeometry = 0,
			clearedChanges = 0,
			groups = NONE,
			group = NONE,
			groupSlice = 0,
			anchor = vector.zero,
			margin = math.huge,
			dirty = false,
		}
		Sights[made] = sight
	end

	SightOf[key] = made

	return made, sight
end

--[[
    Finds what the relay's asks about one viewer read, once a viewer a run:
    its place, its pairs by slot and its own character's team, for the
    life the slot table's changes last gave anti-ESP, which a hold keeps
--]]

local function attend(viewer: Viewer)
	local index: number, sight: Sight = sightOf(viewer)
	local own: number? = viewer.slot

	AskerTeam = nil
	if own ~= nil then
		AskerTeam = teamOf(own, LifeOf[own + 1])
	end

	Store.asker = viewer
	AskerIndex = index
	AskerTargets = sight.targets
end

--[[
    Whether anti-ESP hides a slot from a viewer, which the relay asks once a
    run for each pair relevant to it and not Invisible. An NPC is never
    hidden, nor a player who carries the viewer's team; any other pair is
    made on its first ask, hidden and due at once, and a player pair
    untested for longer than the fail-open time turns visible
--]]

function Asks.isHidden(viewer: Viewer, slot: number): boolean
	if not Store.started then
		error("AntiEsp.isHidden ran before AntiEsp.start", 2)
	end

	local kind: number? = KindOf[slot + 1]
	if kind == nil or kind == NONE then
		-- A value that is no slot is refused by the slot table itself, and a free slot is hidden from no one
		Slots.get(slot)

		return false
	elseif kind == NPC then
		return false
	end

	local generation: number = LifeOf[slot + 1]

	if Store.ran or viewer ~= Store.asker then
		attend(viewer)
	end

	local lying: boolean = kind == LYING
	if not lying and AskerTeam ~= nil and teamOf(slot, generation) == AskerTeam then
		return false
	end

	-- The first ask since a slice ran is the relay's next run
	if Store.ran then
		Store.round += 1
		Store.ran = false
	end

	local pair: number = buffer.readu32(AskerTargets, slot * 4)
	local life: number = Store.lifetime[slot + 1]

	if pair == NONE then
		pair = place(AskerIndex, AskerTargets, slot, life, lying)
	elseif PairLives[pair] ~= life or PairAsked[pair] < Store.round - 1 then
		-- A new life starts afresh, as does a pair the relay left out of its last run, which that run dropped
		fresh(pair, life, lying)
	elseif PairLying[pair] ~= lying then
		rekind(pair, lying)
	end

	PairAsked[pair] = Store.round

	if PairVerdicts[pair] >= HIDDEN and not lying and Store.now - PairChecked[pair] > Store.failOpen then
		PairVerdicts[pair] = FAIL_OPEN
		Store.failOpens += 1
		schedule(pair, NowQueue, DUE_NOW)
	end

	return PairVerdicts[pair] >= HIDDEN
end

--[[
    Takes a viewer's asks about the first count of slots in isHidden's
    place, each one whose quiet bit the last AntiEsp.answers set: the viewer
    is found and the round opened as an ask does, and each pair is stamped
    asked, which is all those asks would change. A count of 0 changes
    nothing. It refuses a call after a slice since those answers, and a slot
    with no pair an ask would stamp, after stamping the slots before it
--]]

function Asks.asked(viewer: Viewer, slots: { number }, count: number)
	if not Store.started then
		error("AntiEsp.asked ran before AntiEsp.start", 2)
	elseif Store.answeredAt ~= Store.slice then
		error("AntiEsp.asked ran with no AntiEsp.answers since the last slice, and quiet bits hold only until one", 2)
	elseif count == 0 then
		return
	end

	if Store.ran or viewer ~= Store.asker then
		attend(viewer)
	end

	-- The first ask since a slice ran is the relay's next run
	if Store.ran then
		Store.round += 1
		Store.ran = false
	end

	local targets: buffer = AskerTargets
	local round: number = Store.round

	for index: number = 1, count do
		local slot: number = slots[index]
		local kind: number? = KindOf[slot + 1]
		local pair: number = NONE
		if kind == PLAYER or kind == LYING then
			pair = buffer.readu32(targets, slot * 4)
		end

		if pair == NONE then
			error(`AntiEsp.asked found no pair of the viewer's with slot {slot} that an ask would stamp`, 2)
		end

		PairAsked[pair] = round
	end
end

--[[
    Keeps the pairs of a viewer the relay leaves out of its run, among the
    first count of slots, as that run's asks would have, but for the
    fail-open, which its next ask applies. A free slot, an NPC, a player
    carrying the viewer's team and the viewer's own slot are passed over;
    any other slot opens the round as an ask does, and the viewer's pair
    with it that the round before asked about is stamped asked in this one,
    a new life started afresh and a sleep or wake moved to its new
    schedule, so no slice drops it and its next ask doesn't start it
    afresh. Any older pair stays dropped, and no pair is made. It refuses a
    value that is no slot, after keeping the slots before it
--]]

function Asks.passed(viewer: Viewer, slots: { number }, count: number)
	if not Store.started then
		error("AntiEsp.passed ran before AntiEsp.start", 2)
	end

	-- A viewer never asked about has no pairs, and its slots are still checked
	local index: number? = SightOf[viewer.key]
	local targets: buffer? = nil
	if index ~= nil then
		local sight: Sight = Sights[index]
		sight.viewer = viewer
		targets = sight.targets
	end

	-- The team of the viewer's own life, as an ask finds it
	local own: number? = viewer.slot
	local team: number? = nil
	if own ~= nil then
		team = teamOf(own, LifeOf[own + 1])
	end

	for at: number = 1, count do
		local slot: number = slots[at]
		local kind: number? = KindOf[slot + 1]
		if kind == nil then
			error(`AntiEsp.passed takes the slot table's slots, not {slot}`, 2)
		end

		local generation: number = LifeOf[slot + 1]
		local lying: boolean = kind == LYING

		-- An ask of these answers without opening a round or stamping a pair, and the relay never asks about the
		-- viewer's own slot
		local mate: boolean = not lying and team ~= nil and teamOf(slot, generation) == team
		if kind == NONE or kind == NPC or slot == own or mate then
			continue
		end

		-- The first ask since a slice ran is the relay's next run, whose first ask of its own then finds its viewer
		-- afresh
		if Store.ran then
			Store.round += 1
			Store.ran = false
			Store.asker = nil
		end

		local pair: number = NONE
		if targets ~= nil then
			pair = buffer.readu32(targets, slot * 4)
		end

		if pair ~= NONE and PairAsked[pair] == Store.round - 1 then
			local life: number = Store.lifetime[slot + 1]
			if PairLives[pair] ~= life then
				fresh(pair, life, lying)
			elseif PairLying[pair] ~= lying then
				rekind(pair, lying)
			end

			PairAsked[pair] = Store.round
		end
	end
end

return Asks
