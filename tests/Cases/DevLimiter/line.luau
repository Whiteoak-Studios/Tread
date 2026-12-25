--[[
    A window's line gives each figure of its summary in its place, to the
    thousandth, and a window that held no frame says so and gives its counts
--]]

--!strict
local Rig = require("../../Fixtures/DevLimiter/Rig")

local RUN_LINE: string =
	"Limiter run 2 G3Load: 3630 Heartbeats in 60.500 s, 60.000 a second, 1 unheld, 2 refused, time() drifts 0.250 ms; busy ms p50 4.210, p90 5.100, p95 5.400, p99 7.800, max 12.345, 0 past the frame; server FPS p10 60.000; HeartbeatTime ms spun p50 0.500, p95 0.600, max 0.750 of 450, unspun p50 0.250, p95 0.300, max 0.500 of 3179; deltaTime ms p50 16.670, p99 16.700, max 17.250; limiter µs p50 2.100, p95 3.200, p99 4.000, max 9.500; heap 51200 KB to 51264 KB; past the top bin: busy 0, spun 0, unspun 0, deltaTime 1, limiter 0"
local EMPTY_LINE: string =
	"Limiter Plain: no frame held, so each figure reads 0; 2 Heartbeats in 0.250 s, 8.000 a second, 2 unheld, 0 refused"

-- A run window's summary, each figure a different value so a figure in the wrong place shows
local RUN: { [string]: any } = {
	name = "G3Load",
	index = 2,
	heartbeats = 3630,
	seconds = 60.5,
	rate = 60,
	unheld = 1,
	refused = 2,
	timeDriftMs = 0.25,
	busyMs = { p50 = 4.21, p90 = 5.1, p95 = 5.4, p99 = 7.8, max = 12.345, over = 0 },
	fpsP10 = 60,
	heartbeatTimeMs = {
		spun = { p50 = 0.5, p95 = 0.6, max = 0.75, count = 450 },
		unspun = { p50 = 0.25, p95 = 0.3, max = 0.5, count = 3179 },
	},
	deltaMs = { p50 = 16.67, p99 = 16.7, max = 17.25 },
	limiterUs = { p50 = 2.1, p95 = 3.2, p99 = 4, max = 9.5 },
	heapKb = { start = 51200, finish = 51264 },
	overflow = { busy = 0, spun = 0, unspun = 0, delta = 1, limiter = 0 },
}

-- A window opened by hand that held no frame
local EMPTY: { [string]: any } = {
	name = "Plain",
	heartbeats = 2,
	seconds = 0.25,
	rate = 8,
	unheld = 2,
	refused = 0,
	timeDriftMs = 0,
	busyMs = { p50 = 0, p90 = 0, p95 = 0, p99 = 0, max = 0, over = 0 },
	fpsP10 = 0,
	heartbeatTimeMs = {
		spun = { p50 = 0, p95 = 0, max = 0, count = 0 },
		unspun = { p50 = 0, p95 = 0, max = 0, count = 0 },
	},
	deltaMs = { p50 = 0, p99 = 0, max = 0 },
	limiterUs = { p50 = 0, p95 = 0, p99 = 0, max = 0 },
	heapKb = { start = 0, finish = 0 },
	overflow = { busy = 0, spun = 0, unspun = 0, delta = 0, limiter = 0 },
}

return function (): (boolean, string | nil)
	local limiter: any = Rig.new().limiter

	local line: string = limiter.line(RUN)
	if line ~= RUN_LINE then
		return false, `A run window's line read "{line}"`
	end

	line = limiter.line(EMPTY)
	if line ~= EMPTY_LINE then
		return false, `A window that held no frame read "{line}"`
	end

	return true, nil
end
