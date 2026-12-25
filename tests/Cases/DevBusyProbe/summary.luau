--[[
    A window's summary gives each gap's percentiles, every count, its rate
    as Heartbeats a second and busy's mean each second, 0 for a second with
    no frame, and keeps them through JSON into a line that names each one
--]]

--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local serde = require("@lune/serde")

local Rig = require("../../Fixtures/DevLimiter/Rig")

local PROBE: string = "dev/Server/BusyProbe.luau"
local HISTOGRAM: string = "dev/Server/Limiter/Histogram.luau"
local CONFIG: string = "dev/Server/Config/BusyProbe.luau"
local NAME: string = "BusyProbe held 1"
local START: number = 100 -- os.clock() as the window opens, in seconds
local SECONDS: number = 3 -- The window's length
local HEARTBEATS: number = 185 -- More than its frames, so a rate over frames shows
local FRAMES: number = 20
local FIRST_SECOND: number = 10 -- Frames 1 to 10 close in second 1, and 11 to 20 in second 3
local BEFORE: number = 5 -- Frames 1 to 5 entered ahead of the limiter's start
local A_FIRST: number = 7 -- Frames 1 to 7 ran the pair's A first
local STEP_MS: number = 0.01 -- How much longer each frame's exit to finish and deltaTime run than the frame before's
local FRAME_APART: number = 0.02 -- Seconds from one frame's start to the next one's
local LATER_SECOND: number = 2 -- Seconds after START that second 3 begins
local LEFT_SECOND: number = 1 -- And second 2, where the frames left out close
local SPOIL_SECONDS: number = 0.0001 -- How far a left-out frame's stamp sits on the wrong side
local PAIR_RUNS: number = 2 -- Each of the Heartbeat pair run once
local MILLISECONDS_PER_SECOND: number = 1000

-- The frames left out, one of each kind, all closing in second 2
local LEFT_OUT: { string } = { "odd", "late", "spilled", "uncovered" }

--[[
    Frame i's gaps: 0.103, 1.203 and 0.303 ms, then 0.403 + 0.01 (i - 1),
    then 14.603, so busy is 2.012 + 0.01 (i - 1) and the frame 16.615 +
    0.01 (i - 1). Of 20 readings p50 is the 10th, p90 the 18th, p95 the
    19th and p99 the 20th, each its bin's upper edge or the exact maximum
--]]

local EXPECTED: { [string]: any } = {
	heartbeats = HEARTBEATS,
	seconds = SECONDS,
	rate = HEARTBEATS / SECONDS,
	frames = FRAMES,
	odd = 1,
	late = 1,
	spilled = 1,
	uncovered = 1,
	aFirst = A_FIRST,
	before = BEFORE,
	gapsMs = {
		afterStart = { p50 = 0.103, p90 = 0.103, p95 = 0.103, p99 = 0.103, max = 0.103 },
		simulation = { p50 = 1.203, p90 = 1.203, p95 = 1.203, p99 = 1.203, max = 1.203 },
		afterSimulation = { p50 = 0.303, p90 = 0.303, p95 = 0.303, p99 = 0.303, max = 0.303 },
		afterHeartbeat = { p50 = 0.5, p90 = 0.58, p95 = 0.59, p99 = 0.593, max = 0.593 },
		idle = { p50 = 14.603, p90 = 14.603, p95 = 14.603, p99 = 14.603, max = 14.603 },
	},
	sumMs = { p50 = 2.11, p99 = 2.202 },
	frameMs = { p50 = 16.71, p99 = 16.805 },
	deltaMs = { p50 = 16.76, p99 = 16.853 }, -- 16.663 + 0.01 (i - 1)
	perSecondMs = { 2.057, 0, 2.157 }, -- The means of frames 1 to 10's busy and of 11 to 20's
}

local LINE: string =
	"BusyProbe held 1: 185 Heartbeats in 3.000 s, 61.667 a second, 20 frames, 1 odd, 1 late, 1 spilled, 1 uncovered, 7 with A first, 5 entered before the start; start to PreSimulation ms p50 0.103, p90 0.103, p95 0.103, p99 0.103, max 0.103; PreSimulation to PostSimulation ms p50 1.203, p90 1.203, p95 1.203, p99 1.203, max 1.203; PostSimulation to the Heartbeat exit ms p50 0.303, p90 0.303, p95 0.303, p99 0.303, max 0.303; the Heartbeat exit to the finish ms p50 0.500, p90 0.580, p95 0.590, p99 0.593, max 0.593; the finish to the next start ms p50 14.603, p90 14.603, p95 14.603, p99 14.603, max 14.603; busy ms p50 2.110, p99 2.202; frame ms p50 16.710, p99 16.805; deltaTime ms p50 16.760, p99 16.853; busy's per-second means 2.057 to 2.157 ms"

-- A dev module loaded fresh, with nothing in its scope but Lune's globals
local function load(path: string): any
	return luau.load(fs.readFile(path), { debugName = path, environment = {} })()
end

--[[
    Frame i, starting startSeconds after START, each handler run once, and
    the next start that closes it. Frames up to BEFORE entered ahead of the
    limiter's start and those up to A_FIRST ran A first
--]]

local function frameAt(index: number, startSeconds: number): ({ [string]: any }, number)
	local base: number = START + startSeconds
	local more: number = (index - 1) * STEP_MS

	local function at(ms: number): number
		return base + ms / MILLISECONDS_PER_SECOND
	end

	return {
		start = at(0),
		entered = index <= BEFORE and at(-0.05) or at(0.05),
		preSimulation = at(0.103),
		postSimulation = at(1.306),
		heartbeat = at(1.609),
		finish = at(2.012 + more),
		stamped = at(1.7),
		deltaTime = (16.663 + more) / MILLISECONDS_PER_SECOND,
		aFirst = index <= A_FIRST,
		preAnimations = 1,
		postSimulations = 1,
		heartbeats = PAIR_RUNS,
	},
		at(16.615 + more)
end

-- Frame 1's stamps starting startSeconds after START, spoiled as kind, so had it counted it would show in each count
local function spoiled(kind: string, startSeconds: number): ({ [string]: any }, number)
	local frame: { [string]: any }, nextStart: number = frameAt(1, startSeconds)

	if kind == "odd" then
		frame.heartbeats = PAIR_RUNS + 1
	elseif kind == "late" then
		frame.finish = frame.heartbeat - SPOIL_SECONDS
	elseif kind == "spilled" then
		frame.finish = nextStart + SPOIL_SECONDS
	else
		frame.stamped = frame.heartbeat - SPOIL_SECONDS
	end

	return frame, nextStart
end

return function (): (boolean, string | nil)
	local BusyProbe: any = load(PROBE)
	local probe: any = BusyProbe.new(load(HISTOGRAM), load(CONFIG).bins, SECONDS, START)

	for index: number = 1, FRAMES do
		local later: boolean = index > FIRST_SECOND
		local startSeconds: number = later and LATER_SECOND + (index - FIRST_SECOND - 1) * FRAME_APART
			or (index - 1) * FRAME_APART

		BusyProbe.add(probe, frameAt(index, startSeconds))

		-- Each frame left out closes in second 2, which must stay empty
		if index == FIRST_SECOND then
			for place: number, kind: string in LEFT_OUT do
				BusyProbe.add(probe, spoiled(kind, LEFT_SECOND + (place - 1) * FRAME_APART))
			end
		end
	end

	local decoded: any = serde.decode("json", serde.encode("json", BusyProbe.summary(probe, HEARTBEATS, SECONDS)))

	local wrong: string? = Rig.mismatch(decoded, EXPECTED, "summary")
	if wrong then
		return false, wrong
	end

	if #decoded.perSecondMs ~= SECONDS then
		return false, `The summary kept {#decoded.perSecondMs} seconds' means, not {SECONDS}`
	end

	local line: string = BusyProbe.line(NAME, decoded)
	if line ~= LINE then
		return false, `The window's line read "{line}"`
	end

	return true, nil
end
