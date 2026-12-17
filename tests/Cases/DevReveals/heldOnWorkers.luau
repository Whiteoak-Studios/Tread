--[[
    A hold seeded in its sink's first call is the relay's sent set with the
    view on a worker and its sink connected while a reveal's round is out,
    and in process reads as one seeded at connect, through a wall's hide
--]]

--!strict
local DevServer = require("../../Fixtures/DevServer/Harness")
local Environment = require("../../Environment")
local SplitSide = require("../../Fixtures/Server/SplitSide")

local CLIENT: string = "src/Network/Client.luau" -- Tread's generated client module, which the viewer loads its own of
local VOLT: string = "ReplicatedStorage.Packages.Volt"
local PROBE: { number } = { 0, 6 } -- Where the viewer stands, x and z over the floor, Seen in sight but for the wall
local WALL_X: number = 3 -- A wall across x here stands between the viewer and Seen
local WALL_SIZE: vector = vector.create(1, 40, 40) -- Tall and wide enough to block every ray across it
local BEFORE: number = 1 -- Ticks run before the viewer joins, so the side's own views are made first
local SETTLE: number = 10 -- Ticks behind the wall, so what the viewer is sent goes as changes to what it acknowledged
local REVEAL_TICKS: number = 20 -- Ticks Seen's first send to the viewer may take once the wall is gone
local CHANGE_TICKS: number = 100 -- Ticks a hide or a send may take, anti-ESP's clock the side's stand-in
local AFTER: number = 5 -- Ticks run past each change
local BEATS: number = 3 -- Heartbeats a tick, as SplitSide.ticks runs them
local DELAY: number = 100 -- Milliseconds of interpolation delay the viewer's Moves report
local TARGET: string = "Seen"
local NAMES: { string } = { "Client", "Seen", "Hidden", "Moderator" } -- Lockstep's characters, each compared
local DISPATCH: string = "^dispatch " -- How the side's arrivals mark each round sent to its first worker

type Driven = SplitSide.Driven

-- The viewer: a player on the side's mock with a copy of Tread's client module of its own, which acknowledges the
-- newest block it heard, the change records the first block revealing Seen to it carried, and what its Moves are
-- encoded with
type Probe = {
	key: any,
	network: any,
	newest: number,
	watched: number, -- Seen's slot
	changes: number?,
	Move: any,
	move: any,
	layout: any,
	limits: any,
}

-- The rounds the side has sent its first worker
local function dispatches(driven: Driven): number
	local count: number = 0
	for _, arrival: string in driven.side.arrivals do
		if string.find(arrival, DISPATCH) then
			count += 1
		end
	end

	return count
end

--[[
    One tick as SplitSide.ticks runs it, the viewer's Move acknowledging the
    newest block it heard filed beside the client's command, after called
    once each Heartbeat
--]]

local function tick(driven: Driven, probe: Probe, after: () -> ())
	driven.tick += 1
	if driven.tick > 1 then
		driven.fileOn(driven.side.client, driven.tick)
	end

	local move: any = probe.move
	probe.Move.encode(move, {}, 0, probe.newest, 0, DELAY, probe.layout, probe.limits)
	probe.network.Move.fire(move.command, move.acknowledged, move.received, move.delay, move.commands)
	probe.network.flush()
	driven.side.rig:deliver()

	for _ = 1, BEATS do
		SplitSide.beat(driven, SplitSide.THIRD)
		after()
	end
end

-- A Heartbeat's after that does nothing
local function nothing() end

--[[
    A side relaying on stand-in workers or in process with the split on, a
    tick run, the viewer joined and built, and the ticks it settles in with
    the wall between it and Seen, which then goes
--]]

local function build(workers: boolean, Tread: any): (Driven, Probe)
	local driven: Driven = SplitSide.new({ split = true, workers = workers, clock = true })
	SplitSide.ticks(driven, BEFORE)

	local side: any = driven.side
	local rig: any = side.rig
	local volt: any = rig.globals.require(rig.globals.game:GetService("ReplicatedStorage").Packages.Volt)
	local network: any = Environment.load(CLIENT, { [VOLT] = volt })
	local Move: any = rig:require(rig.tread.Codec.Move)
	local Fields: any = rig:require(rig.tread.Codec.Fields)
	local probe: Probe = {
		key = nil,
		network = network,
		newest = 0,
		watched = side.characters[TARGET]._slot,
		changes = nil,
		Move = Move,
		move = Move.new(),
		layout = Fields.compile(rig.shared.fields),
		limits = { lean = rig.shared.step.lean, headCone = rig.shared.step.headCone },
	}

	network.Relay.on(function (data: buffer)
		local block: { [string]: any } = Tread.decode(Tread.CODEC_VERSION, "relay", data)
		probe.newest = block.sequence

		for _, reveal: any in block.reveals do
			if reveal.slot == probe.watched and probe.changes == nil then
				probe.changes = #block.changes
			end
		end
	end)

	network.flush()
	rig:deliver()

	probe.key = rig.mock.players[#rig.mock.players]
	side.server:create(probe.key, rig:at(PROBE[1], PROBE[2]))

	local removeWall: () -> () = rig:wall(vector.create(WALL_X, rig.floor + WALL_SIZE.y / 4, 0), WALL_SIZE)
	for _ = 1, SETTLE do
		tick(driven, probe, nothing)
	end

	removeWall()

	return driven, probe
end

--[[
    A dry pass: the Heartbeat since the wall went after which the sink
    connects, on the workers the one that sent the round whose finish first
    holds the viewer sent Seen, and in process the one before the Heartbeat
    whose run did, 0 for before the first, nil when no send came
--]]

local function connectBeat(workers: boolean, Tread: any): number?
	local driven: Driven, probe: Probe = build(workers, Tread)
	local side: any = driven.side
	local Relay: any = side.rig:require(side.rig.tread.Server.Relay)

	local beat: number = 0
	local sentBeat: number? = nil -- The Heartbeat that sent the newest round since the wall went
	local dispatched: number = dispatches(driven)
	local found: number? = nil

	for _ = 1, REVEAL_TICKS do
		tick(driven, probe, function ()
			beat += 1

			-- Read before this Heartbeat's own dispatch is counted, so a finish here names the round before it
			if found == nil and Relay.isSent(probe.key, probe.watched) then
				if workers then
					found = sentBeat
				else
					found = beat - 1
				end
			end

			local count: number = dispatches(driven)
			if count > dispatched then
				dispatched = count
				sentBeat = beat
			end
		end)

		if found ~= nil then
			break
		end
	end

	return found
end

--[[
    The pass itself, alike up to the Heartbeat given, where the sink and a
    hold seeded at connect start, then on through the wall's hide and send,
    giving why it failed, or nil
--]]

local function drive(workers: boolean, at: number, Reveals: any, Tread: any): string?
	local driven: Driven, probe: Probe = build(workers, Tread)
	local side: any = driven.side
	local server: any = side.server
	local Relay: any = side.rig:require(side.rig.tread.Server.Relay)
	local key: any = probe.key
	local slot: number = probe.watched
	local generation: number = side.characters[TARGET]._generation

	-- The viewer's keyframe from the server, decoded
	local function keyframe(): { [string]: any }
		return Tread.decode(Tread.CODEC_VERSION, "keyframe", server:keyframe(key))
	end

	local watch: any = nil
	local atConnect: { [number]: number } = {} -- The hold as the probe kept it before, seeded at connect
	local stop: (() -> ())? = nil
	local sinks: number = 0
	local stale: boolean = false -- Whether the first sink found Seen sent while the hold seeded at connect lacked it
	local sentSinks: number, unsentSinks: number = 0, 0
	local failure: string? = nil

	-- Starts the watcher, the hold seeded at connect and the sink that compares both with the relay
	local function connect()
		watch = Reveals.watcher(key, "Probe", false, function (): any
			return nil
		end, keyframe)

		Reveals.seed(atConnect, keyframe())

		stop = server:observe(key, function (_: number, data: buffer)
			local frame: { [string]: any } = Tread.decode(Tread.CODEC_VERSION, "tap", data)
			Reveals.take(watch, frame)
			Reveals.apply(atConnect, frame)
			sinks += 1

			for _, name: string in NAMES do
				local character: any = side.characters[name]
				local sent: boolean = Relay.isSent(key, character._slot)
				local held: boolean = watch.held[character._slot] == character._generation
				local before: boolean = atConnect[character._slot] == character._generation
				if failure ~= nil then
					break
				elseif held ~= sent then
					failure = `On sink {sinks} the relay held {name} sent {sent} and the first-sink hold {held}`
				elseif not workers and before ~= held then
					failure = `In process on sink {sinks} the hold seeded at connect held {name} {before}, not {held}`
				end
			end

			local sentTarget: boolean = Relay.isSent(key, slot)
			if sinks == 1 and sentTarget and atConnect[slot] ~= generation then
				stale = true
			end

			if sentTarget then
				sentSinks += 1
			else
				unsentSinks += 1
			end
		end)
	end

	local beat: number = 0

	-- Counts each Heartbeat, connecting on the one given
	local function after()
		beat += 1
		if beat == at then
			connect()
		end
	end

	if at == 0 then
		connect()
	end

	-- Ticks until the relay's hold of Seen is as wanted, past the connect, and AFTER more
	local function waitFor(wanted: boolean): boolean
		for _ = 1, CHANGE_TICKS do
			tick(driven, probe, after)
			if watch ~= nil and Relay.isSent(key, slot) == wanted then
				for _ = 1, AFTER do
					tick(driven, probe, after)
				end

				return true
			end
		end

		return false
	end

	if not waitFor(true) then
		return `The viewer was never sent Seen past the connect at Heartbeat {at}`
	end

	-- The viewer's view is where the pass put it, so the window below is the worker path's
	local inProcess: number = Relay.homes()
	if workers and inProcess ~= 0 then
		return `{inProcess} views stayed in process on the workers' side`
	elseif workers and not stale then
		local changes: string = `{probe.changes} change records rode with Seen's reveal`
		return `The first sink found Seen sent and the hold seeded at connect holding it; {changes}`
	elseif not workers and stale then
		return "In process the hold seeded at connect lacked Seen at the first sink"
	end

	local removeWall: () -> () = side.rig:wall(vector.create(WALL_X, side.rig.floor + WALL_SIZE.y / 4, 0), WALL_SIZE)
	if not waitFor(false) then
		return `The wall never hid Seen from the viewer within {CHANGE_TICKS} ticks`
	end

	removeWall()
	if not waitFor(true) then
		return `With the wall gone the viewer was not sent Seen again within {CHANGE_TICKS} ticks`
	end

	if stop then
		stop()
	end

	if failure then
		return failure
	elseif sentSinks == 0 or unsentSinks == 0 then
		return `The sinks saw Seen sent {sentSinks} times and unsent {unsentSinks}, not both`
	end

	return nil
end

return function (): (boolean, string | nil)
	local dev: DevServer.Loaded = DevServer.load()
	local Reveals: any = dev.require(dev.game:GetService("ServerScriptService").Server.Reveals)
	local Tread: any = dev.require(dev.game:GetService("ReplicatedStorage").Packages.Tread)

	for _, workers: boolean in { true, false } do
		local mode: string = workers and "on the workers" or "in process"
		local at: number? = connectBeat(workers, Tread)
		if at == nil then
			return false, `{mode}, the dry pass never sent the viewer Seen within {REVEAL_TICKS} ticks`
		end

		local failure: string? = drive(workers, at, Reveals, Tread)
		if failure then
			return false, `{mode}: {failure}`
		end
	end

	return true, nil
end
