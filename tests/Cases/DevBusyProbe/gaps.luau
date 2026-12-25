--[[
    A closed frame puts each of its five gaps in its own histogram, busy
    from its start to its finish as the limiter's runs, the idle after the
    finish left out of busy, and the frame as all five together
--]]

--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")

local Rig = require("../../Fixtures/DevLimiter/Rig")

local PROBE: string = "dev/Server/BusyProbe.luau"
local HISTOGRAM: string = "dev/Server/Limiter/Histogram.luau"
local CONFIG: string = "dev/Server/Config/BusyProbe.luau"
local START: number = 50 -- os.clock() as each window opens, in seconds
local SECONDS: number = 60 -- Each window's length
local HEARTBEATS: number = 1 -- The one frame's
local DELTA_MS: number = 16.663
local MILLISECONDS_PER_SECOND: number = 1000
local PAIR_RUNS: number = 2 -- Each of the Heartbeat pair run once

-- A frame's stamps in ms after START, its next start among them
type Stamps = {
	start: number,
	entered: number,
	preSimulation: number,
	postSimulation: number,
	heartbeat: number,
	finish: number,
	stamped: number,
	aFirst: boolean,
	nextStart: number,
}

-- The limiter starts at 10 ms, after the probe's entry, and its stamp lands after the pair's. Each gap sits 0.3 of
-- a 0.01 ms bin past an edge and busy 0.2, so float error never moves a reading across one
local HELD: Stamps = {
	start = 10,
	entered = 9.95,
	preSimulation = 10.103,
	postSimulation = 11.306,
	heartbeat = 11.609,
	finish = 12.012,
	stamped = 11.7,
	aFirst = true,
	nextStart = 26.615,
}

-- With the limiter off the probe's entry is the start and the pair's own stamp the finish, the gaps the same
local FREE: Stamps = {
	start = 100,
	entered = 100,
	preSimulation = 100.103,
	postSimulation = 101.306,
	heartbeat = 101.609,
	finish = 102.012,
	stamped = 102.012,
	aFirst = false,
	nextStart = 116.615,
}

-- Each gap of both frames, one reading a histogram, so every percentile reads it exactly
local GAPS: { [string]: any } = {
	afterStart = { p50 = 0.103, p90 = 0.103, p95 = 0.103, p99 = 0.103, max = 0.103 },
	simulation = { p50 = 1.203, p90 = 1.203, p95 = 1.203, p99 = 1.203, max = 1.203 },
	afterSimulation = { p50 = 0.303, p90 = 0.303, p95 = 0.303, p99 = 0.303, max = 0.303 },
	afterHeartbeat = { p50 = 0.403, p90 = 0.403, p95 = 0.403, p99 = 0.403, max = 0.403 },
	idle = { p50 = 14.603, p90 = 14.603, p95 = 14.603, p99 = 14.603, max = 14.603 },
}

-- Busy is the first four gaps, 2.012 ms, and the frame all five, 16.615
local HELD_FIGURES: { [string]: any } = {
	frames = 1,
	odd = 0,
	late = 0,
	spilled = 0,
	uncovered = 0,
	aFirst = 1,
	before = 1,
	gapsMs = GAPS,
	sumMs = { p50 = 2.012, p99 = 2.012 },
	frameMs = { p50 = 16.615, p99 = 16.615 },
	deltaMs = { p50 = DELTA_MS, p99 = DELTA_MS },
}

local FREE_FIGURES: { [string]: any } = {
	frames = 1,
	odd = 0,
	late = 0,
	spilled = 0,
	uncovered = 0,
	aFirst = 0,
	before = 0,
	gapsMs = GAPS,
	sumMs = { p50 = 2.012, p99 = 2.012 },
	frameMs = { p50 = 16.615, p99 = 16.615 },
	deltaMs = { p50 = DELTA_MS, p99 = DELTA_MS },
}

-- A dev module loaded fresh, with nothing in its scope but Lune's globals
local function load(path: string): any
	return luau.load(fs.readFile(path), { debugName = path, environment = {} })()
end

-- A stamp in ms after START as os.clock() reads it
local function at(ms: number): number
	return START + ms / MILLISECONDS_PER_SECOND
end

-- One window that closes one frame of those stamps, each handler run once, and its summary
local function closed(BusyProbe: any, histogram: any, bins: any, stamps: Stamps): any
	local probe: any = BusyProbe.new(histogram, bins, SECONDS, START)

	BusyProbe.add(probe, {
		start = at(stamps.start),
		entered = at(stamps.entered),
		preSimulation = at(stamps.preSimulation),
		postSimulation = at(stamps.postSimulation),
		heartbeat = at(stamps.heartbeat),
		finish = at(stamps.finish),
		stamped = at(stamps.stamped),
		deltaTime = DELTA_MS / MILLISECONDS_PER_SECOND,
		aFirst = stamps.aFirst,
		preAnimations = 1,
		postSimulations = 1,
		heartbeats = PAIR_RUNS,
	}, at(stamps.nextStart))

	return BusyProbe.summary(probe, HEARTBEATS, SECONDS)
end

return function (): (boolean, string | nil)
	local BusyProbe: any = load(PROBE)
	local histogram: any = load(HISTOGRAM)
	local bins: any = load(CONFIG).bins

	local wrong: string? = Rig.mismatch(closed(BusyProbe, histogram, bins, HELD), HELD_FIGURES, "held")
	if wrong then
		return false, wrong
	end

	wrong = Rig.mismatch(closed(BusyProbe, histogram, bins, FREE), FREE_FIGURES, "free")
	if wrong then
		return false, wrong
	end

	return true, nil
end
