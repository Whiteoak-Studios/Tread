--[[
    With a round out on the workers every sink of a tick runs on its
    finish's Heartbeat, where the probe stamps, an in-process player's too,
    a Heartbeat after that player's blocks left at the dispatch's flush
--]]

--!strict
local SplitSide = require("../../Fixtures/Server/SplitSide")

local HELD: number = SplitSide.CALM - 1 -- A tick held for the client's round before the split engages
local DEFERRING: number = SplitSide.CALM + 1 -- A tick the split defers
local PLACE: { number } = { 3, -6 } -- Where the in-process player's character is built, x and z over the floor

type Driven = SplitSide.Driven

return function (): (boolean, string | nil)
	local driven: Driven = SplitSide.new({ split = true, workers = true, clock = true })
	local side: any = driven.side
	local Relay: any = side.rig:require(side.rig.tread.Server.Relay)

	-- Every first view is made on a worker on tick 1; the second player's, made on tick 2, stays in process
	SplitSide.ticks(driven, 1)
	Relay.useWorkers(false)
	local near: SplitSide.Listener = SplitSide.listener(driven)
	side.server:create(near.key, side.rig:at(PLACE[1], PLACE[2]))
	SplitSide.ticks(driven, 1)
	Relay.useWorkers(true)

	-- The Heartbeat each viewer's sink first heard each tick on, read before the Heartbeat's flags are kept
	local sunk: { [string]: { [number]: number } } = { near = {}, client = {} }

	-- A viewer's sink, marking the Heartbeat it first heard each tick on
	local function sinkOf(name: string): (tick: number, data: buffer) -> ()
		return function (tick: number, _: buffer)
			if sunk[name][tick] == nil then
				sunk[name][tick] = #driven.flags + 1
			end
		end
	end

	local stopNear: () -> () = side.server:observe(near.key, sinkOf("near"))
	local stopClient: () -> () = side.server:observe(side.keys.Client, sinkOf("client"))
	SplitSide.ticks(driven, DEFERRING - 2)
	stopNear()
	stopClient()

	-- Before the split a held tick's blocks leave on its own Heartbeat and its sinks run on the next; once it defers
	-- they leave on the Heartbeat after its own and its sinks run on the one after that
	for _, tick: number in { HELD, DEFERRING } do
		local own: number = SplitSide.place(tick, 1)
		local deferred: boolean = bit32.band(driven.flags[own + 1], side.Tick.DEFERRED) ~= 0
		local sent: number = own
		if tick == DEFERRING then
			sent = own + 1
		end

		local blocks: { number } = SplitSide.heardOf(near, "relay", tick)
		if deferred ~= (tick == DEFERRING) then
			return false, `Tick {tick} deferred {deferred}, its next Heartbeat's flags {driven.flags[own + 1]}`
		elseif #blocks == 0 then
			return false, `Tick {tick} sent the in-process player no block`
		end

		for _, beat: number in blocks do
			if beat ~= sent then
				return false, `A block of tick {tick} reached the in-process player at Heartbeat {beat}, not {sent}`
			end
		end

		if sunk.near[tick] ~= sent + 1 or sunk.client[tick] ~= sent + 1 then
			local heard: string = `the in-process player's at {sunk.near[tick]} and the client's at {sunk.client[tick]}`
			return false, `Tick {tick}'s sinks ran {heard}, not both at Heartbeat {sent + 1}`
		end
	end

	return true, nil
end
