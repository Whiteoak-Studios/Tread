--[[
    The owner's clock held at its lead: each newer OwnerState's queue read
    for the lead and the round trip, the search for a lead an empty queue
    hides, and the acknowledgments an agreeing state is sent as
--]]

--!strict
--!native
local Commands = require(script.Parent.Commands)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Sequence = require(script.Parent.Parent.Parent.Codec.Sequence)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)

local WRAP: number = Constants.U16_VALUES -- The numbers a u16 command number or wire tick holds

type Run = Store.Run
type State = State.State
type Ticks = Store.Ticks

local Server: State = Store.server

local Lead = {}

--[[
    One move of the search for a lead an empty queue doesn't show, with the
    round trip known only to lie from floor to ceiling, so the lead lies from
    past less the ceiling to past less the floor. One that may be past the
    queue's reach holds back until even the most it can be is the target.
    Otherwise it is at most 0, so the floor rises to past and the clock
    skips forward by the target. A floor past the search's limit starts the
    search again from no bounds, with the limit doubled
--]]

local function search(ticks: Ticks, past: number, target: number)
	local least: number = past - Store.ceiling
	local most: number = past - Store.floor

	if least > 0 or most >= ticks.ahead then
		Store.hold = math.max(math.round(most - target), 0)
	else
		Store.floor = past

		if Store.floor > Store.ceiling then
			Store.ceiling = math.huge
		end

		if Store.floor > Store.limit then
			Store.floor = 0
			Store.ceiling = math.huge
			Store.limit = math.max(Store.limit, 1) * 2
			Store.hold = math.max(math.round(past - target), 0)
		else
			Store.newest = (Store.newest + math.max(math.round(target), 1)) % WRAP
		end
	end

	Store.moved = true
	Store.settle = (Store.newest + 1) % WRAP
	Store.rate = 1
end

--[[
    Holds the client's clock at its lead, the commands the server holds
    queued past the tick it runs. A queue its newest commands are feeding,
    between empty and the ahead limit, shows the lead, and with room left
    the round trip in commands too; any other shows it only through that
    trip. A queue left empty past a trip's OwnerStates where the trip puts a
    lead it would show proves the trip wrong, and the clock searches. A
    search that moved the clock ends with the lead lifted to the target and
    eased down from there to the band's bottom. Past the resync from the
    band's middle it snaps, and judges nothing more until the server's tick
    reaches the first command after the snap
--]]

local function clock(run: Run)
	local ticks: Ticks = run.settings.ticks
	local depth: number = Server.depth
	local top: number = (Server.tick + depth) % WRAP
	local furthest: number? = Store.top
	local fed: boolean = furthest == nil or Sequence.difference(top, furthest) > 0
	local queued: boolean = fed and depth > 0 and depth < ticks.ahead

	if fed then
		Store.top = top
	end

	if queued then
		Store.tickOffset = Sequence.difference(Server.command, Server.tick)
	end

	local base: number = (Server.tick + Store.tickOffset) % WRAP -- The number of the command the server's tick runs
	local past: number = Sequence.difference(Store.newest, base)
	local trip: number? = Store.trip
	local lead: number = depth

	-- Commands queued arrived before their ticks, so the round trip is at most past less them
	if Store.searching and depth > 0 then
		Store.ceiling = math.min(Store.ceiling, past - depth)

		-- A floor above it was raised before the trip shrank, and holds no more
		if Store.floor > Store.ceiling then
			Store.floor = 0
		end
	end

	-- A full queue may have dropped newer commands, and an OwnerState read with no command made since the last, as
	-- after a frozen frame, misses commands its round trip counts, so neither shows the trip
	if queued and depth < ticks.ahead - 1 and Store.issued then
		Store.trip = past - depth

		-- A search's last skip lands anywhere from the band's bottom up, where a drift under a tick empties the queue
		if Store.searching and Store.moved then
			Store.landing = true
			Store.easing = true
		end

		Store.searching = false
	end

	Store.issued = false

	if queued then
		lead = depth
	elseif Store.searching then
		lead = past - Store.floor
	elseif trip then
		lead = past - trip
	end

	local settle: number? = Store.settle
	if settle then
		if Sequence.difference(base, settle) < 0 then
			Store.rate = 1

			return
		end

		Store.settle = nil
	end

	-- An empty queue where the trip puts a lead it would show doubts it, until commands in flight would have landed
	local doubted: boolean = depth == 0 and trip ~= nil and lead > 0 and lead < ticks.ahead
	if doubted then
		Store.doubt += 1
	else
		Store.doubt = 0
	end

	local landing: boolean = Store.landing
	Store.landing = false

	-- Eased down from above, the clock stops as the queue first reads the band's bottom, most of a tick above it
	if Store.easing and not landing and lead <= ticks.leadMin then
		Store.easing = false
	end

	local target: number = (ticks.leadMin + ticks.leadMax) / 2
	if depth == 0 and Store.searching then
		search(ticks, past, target)
	elseif doubted and trip and Store.doubt > trip then
		Store.trip = nil
		Store.searching = true
		Store.moved = false
		Store.easing = false
		Store.floor = 0
		Store.ceiling = math.huge
		Store.limit = math.max(trip, 0) + ticks.ahead
		search(ticks, past, target)
	elseif lead < target - ticks.resync or (landing and math.round(target - lead) >= 1) then
		Store.newest = (Store.newest + math.round(target - lead)) % WRAP
		Store.settle = (Store.newest + 1) % WRAP
		Store.rate = 1
	elseif lead > target + ticks.resync then
		Store.hold = math.round(lead - target)
		Store.settle = (Store.newest + 1) % WRAP
		Store.rate = 1
	elseif lead < ticks.leadMin then
		Store.rate = 1 + ticks.nudge
	elseif lead > ticks.leadMax or (Store.easing and lead > ticks.leadMin) then
		Store.rate = 1 - ticks.nudge
	else
		Store.rate = 1
	end
end

--[[
    What each newer OwnerState and acknowledgment does once it is held: its
    tick read, its command acknowledged, the commands no Move repeats
    released, and the clock held at its lead
--]]

function Lead.accept(run: Run)
	Store.lastTick = Server.tick
	if Sequence.difference(Server.command, Store.acked) > 0 then
		Store.acked = Server.command
	end

	Commands.release()
	clock(run)
end

--[[
    Reads an acknowledgment, an OwnerState's first bytes sent alone since
    the server's state agreed with the check of the command it ran: its
    command, tick and depth go into the server's state, and the rest is
    what an OwnerState that fits with nothing to shift does, so the body
    and every prediction stay as they are. One before the body, or no newer
    than the last read, changes nothing
--]]

function Lead.acknowledge(run: Run, data: buffer)
	local serverTick: number = buffer.readu16(data, 2)
	if not Store.body or Sequence.difference(serverTick, Store.lastTick) <= 0 then
		return
	end

	Server.command = buffer.readu16(data, 0)
	Server.tick = serverTick
	Server.depth = buffer.readu8(data, 4)
	Lead.accept(run)
end

return Lead
