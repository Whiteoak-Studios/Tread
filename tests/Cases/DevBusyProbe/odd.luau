--[[
    A frame with a stamp missing or out of order, a handler run too often or
    too seldom, a stale next start or a start that never moved on counts
    odd; one late, spilled or uncovered counts as that; none adds a reading
--]]

--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")

local Rig = require("../../Fixtures/DevLimiter/Rig")

local PROBE: string = "dev/Server/BusyProbe.luau"
local HISTOGRAM: string = "dev/Server/Limiter/Histogram.luau"
local CONFIG: string = "dev/Server/Config/BusyProbe.luau"
local START: number = 50 -- os.clock() as the window opens, in seconds
local SECONDS: number = 3 -- The window's length
local HEARTBEATS: number = 11 -- One a frame
local DELTA_MS: number = 16.663
local MILLISECONDS_PER_SECOND: number = 1000
local PAIR_RUNS: number = 2 -- Each of the Heartbeat pair run once
local ODD: number = 7 -- The frames counted odd

-- The kinds a closed frame can count as, each a count in the probe
local KINDS: { string } = { "frames", "odd", "late", "spilled", "uncovered" }

-- The good frame's figures, as gaps.luau's held frame: each gap 0.3 of a bin past an edge and busy 0.2
local GOOD: { [string]: any } = {
	frames = 1,
	odd = ODD,
	late = 1,
	spilled = 1,
	uncovered = 1,
	aFirst = 0,
	before = 0,
	gapsMs = {
		afterStart = { p50 = 0.103, max = 0.103 },
		simulation = { p50 = 1.203, max = 1.203 },
		afterSimulation = { p50 = 0.303, max = 0.303 },
		afterHeartbeat = { p50 = 0.403, max = 0.403 },
		idle = { p50 = 14.603, max = 14.603 },
	},
	sumMs = { p50 = 2.012, p99 = 2.012 },
	frameMs = { p50 = 16.615, p99 = 16.615 },
	deltaMs = { p50 = DELTA_MS, p99 = DELTA_MS },
	perSecondMs = { 2.012, 0, 0 }, -- Every frame closes in the window's first second
}

-- A dev module loaded fresh, with nothing in its scope but Lune's globals
local function load(path: string): any
	return luau.load(fs.readFile(path), { debugName = path, environment = {} })()
end

-- A stamp in ms after START as os.clock() reads it
local function at(ms: number): number
	return START + ms / MILLISECONDS_PER_SECOND
end

--[[
    A good held frame starting offset ms after START, each handler run
    once and the probe's entry after the limiter's start, and the next
    start that closes it
--]]

local function good(offset: number): ({ [string]: any }, number)
	return {
		start = at(offset),
		entered = at(offset + 0.05),
		preSimulation = at(offset + 0.103),
		postSimulation = at(offset + 1.306),
		heartbeat = at(offset + 1.609),
		finish = at(offset + 2.012),
		stamped = at(offset + 1.7),
		deltaTime = DELTA_MS / MILLISECONDS_PER_SECOND,
		aFirst = false,
		preAnimations = 1,
		postSimulations = 1,
		heartbeats = PAIR_RUNS,
	},
		at(offset + 16.615)
end

return function (): (boolean, string | nil)
	local BusyProbe: any = load(PROBE)
	local probe: any = BusyProbe.new(load(HISTOGRAM), load(CONFIG).bins, SECONDS, START)
	local expected: { [string]: number } = { frames = 0, odd = 0, late = 0, spilled = 0, uncovered = 0 }

	-- Closes a frame and checks the window counted it as the kind given, and nothing else
	local function close(name: string, frame: { [string]: any }, nextStart: number, kind: string): string?
		expected[kind] += 1
		BusyProbe.add(probe, frame, nextStart)

		for _, counted: string in KINDS do
			if probe[counted] ~= expected[counted] then
				return `{name} left {probe[counted]} {counted}, not {expected[counted]}`
			end
		end

		return nil
	end

	-- The window's first frame, its record as made with no stamp taken and no handler run
	local _, firstNext: number = good(0)
	local wrong: string? = close("A first frame with no start", {
		start = 0,
		entered = 0,
		preSimulation = 0,
		postSimulation = 0,
		heartbeat = 0,
		finish = 0,
		stamped = 0,
		deltaTime = 0,
		aFirst = false,
		preAnimations = 0,
		postSimulations = 0,
		heartbeats = 0,
	}, firstNext, "odd")

	local frame: { [string]: any }, nextStart: number = good(100)
	wrong = wrong or close("The good frame", frame, nextStart, "frames")

	-- The limiter's start before its first frame
	frame, nextStart = good(200)
	frame.start = 0
	wrong = wrong or close("A frame with its start missing", frame, nextStart, "odd")

	frame, nextStart = good(300)
	frame.postSimulation = at(300.003)
	wrong = wrong or close("A frame with PostSimulation before PreSimulation", frame, nextStart, "odd")

	frame, nextStart = good(400)
	frame.heartbeats = PAIR_RUNS + 1
	wrong = wrong or close("A frame whose pair ran a member twice", frame, nextStart, "odd")

	frame, nextStart = good(450)
	frame.heartbeats = PAIR_RUNS - 1
	wrong = wrong or close("A frame whose pair ran one member alone", frame, nextStart, "odd")

	-- The limiter didn't start again, so the next start is this frame's own
	local stale: { [string]: any } = good(500)
	wrong = wrong or close("A frame closed with a stale next start", stale, stale.start, "odd")

	-- And the frame after it opens on that same start
	frame, nextStart = good(517)
	frame.start = stale.start
	wrong = wrong or close("A frame whose start never moved on", frame, nextStart, "odd")

	-- The finish read is the frame before's, as when this frame's stamp hasn't run by the next PreSimulation
	frame, nextStart = good(600)
	frame.finish = at(601.509)
	wrong = wrong or close("A frame whose finish came before its Heartbeat exit", frame, nextStart, "late")

	frame, nextStart = good(700)
	frame.finish = nextStart + 0.1 / MILLISECONDS_PER_SECOND
	wrong = wrong or close("A frame whose finish came after the next start", frame, nextStart, "spilled")

	-- The pair's own stamp ran ahead of its later member's exit, though the finish read came after
	frame, nextStart = good(800)
	frame.stamped = at(801.5)
	wrong = wrong or close("A frame whose pair's stamp came before its exit", frame, nextStart, "uncovered")

	wrong = wrong or Rig.mismatch(BusyProbe.summary(probe, HEARTBEATS, SECONDS), GOOD, "window")
	if wrong then
		return false, wrong
	end

	return true, nil
end
