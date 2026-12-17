--[[
    A held frame counts as before when the probe's PreAnimation entry came
    ahead of the limiter's start, and one entered at the start or after it,
    ahead of the finish, doesn't; with the limiter off none ever counts
--]]

--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")

local PROBE: string = "dev/Server/BusyProbe.luau"
local HISTOGRAM: string = "dev/Server/Limiter/Histogram.luau"
local CONFIG: string = "dev/Server/Config/BusyProbe.luau"
local START: number = 50 -- os.clock() as each window opens, in seconds
local SECONDS: number = 3 -- Each window's length
local DELTA_MS: number = 16.663
local MILLISECONDS_PER_SECOND: number = 1000
local PAIR_RUNS: number = 2 -- Each of the Heartbeat pair run once

-- Each held frame's start and its entry, in ms after START, and the before count once it closes
type Entry = { name: string, start: number, entered: number, before: number }

local HELD: { Entry } = {
	{ name = "An entry ahead of the limiter's start", start = 100, entered = 99.95, before = 1 },
	{ name = "An entry at the start", start = 200, entered = 200, before = 1 },
	{ name = "An entry after the start", start = 300, entered = 300.05, before = 1 },
	{ name = "Another entry ahead of the start", start = 400, entered = 399.9, before = 2 },
}

-- Each free frame's start, which is its entry
local FREE: { number } = { 100, 200 }

-- A dev module loaded fresh, with nothing in its scope but Lune's globals
local function load(path: string): any
	return luau.load(fs.readFile(path), { debugName = path, environment = {} })()
end

-- A stamp in ms after START as os.clock() reads it
local function at(ms: number): number
	return START + ms / MILLISECONDS_PER_SECOND
end

-- Closes a good frame from start, entered where given, each handler run once and its finish 2.012 ms on
local function close(BusyProbe: any, probe: any, start: number, entered: number)
	BusyProbe.add(probe, {
		start = at(start),
		entered = at(entered),
		preSimulation = at(start + 0.103),
		postSimulation = at(start + 1.306),
		heartbeat = at(start + 1.609),
		finish = at(start + 2.012),
		stamped = at(start + 1.7),
		deltaTime = DELTA_MS / MILLISECONDS_PER_SECOND,
		aFirst = false,
		preAnimations = 1,
		postSimulations = 1,
		heartbeats = PAIR_RUNS,
	}, at(start + 16.615))
end

return function (): (boolean, string | nil)
	local BusyProbe: any = load(PROBE)
	local histogram: any = load(HISTOGRAM)
	local bins: any = load(CONFIG).bins

	local held: any = BusyProbe.new(histogram, bins, SECONDS, START)
	for index: number, entry: Entry in HELD do
		close(BusyProbe, held, entry.start, entry.entered)

		if held.frames ~= index or held.before ~= entry.before then
			local counted: string = `{held.frames} frames and {held.before} before, not {index} and {entry.before}`

			return false, `{entry.name} left {counted}`
		end
	end

	local free: any = BusyProbe.new(histogram, bins, SECONDS, START)
	for index: number, start: number in FREE do
		close(BusyProbe, free, start, start)

		if free.frames ~= index or free.before ~= 0 then
			return false, `A free frame left {free.frames} frames and {free.before} before, not {index} and 0`
		end
	end

	return true, nil
end
