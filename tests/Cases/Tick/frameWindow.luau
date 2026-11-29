--[[
    The frame times walk back from the newest Heartbeat while the deltas
    summed stay within 10 s, the newest always among them, at Heartbeats of
    any length, and at most the per-Heartbeat ring's 2,400 when they're short
--]]

--!strict
local Environment = require("../../Environment")
local Frames = require("../../Fixtures/Server/Frames")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local RATE: number = 20
local CATCH_UP: number = 2
local UNIT: number = 1 / 1024 -- Seconds of one cost unit, a power of two so every sum stays exact

-- Long Heartbeats: five of 2.5 s, the oldest of them past the window, then one longer than the window
local LONG: number = 2.5
local LONG_COSTS: { number } = { 64, 8, 1, 2, 4 } -- Each long Heartbeat's slice in units
local LONG_TIMES: string = "4,2,1,8" -- The four whose deltas sum to 10 s, newest first
local LONGER: number = 12
local LONGER_COST: number = 16

-- Short Heartbeats, each slice costing its Heartbeat's number in units: 1,000 of 1/64 s, 640 of them in 10 s, and
-- 2,600 of 1/256 s, more than the 2,560 in 10 s, so the ring's 2,400 newest
local SHORT: number = 1 / 64
local SHORT_BEATS: number = 1000
local SHORT_KEPT: number = 640
local SHORTER: number = 1 / 256
local SHORTER_BEATS: number = 2600
local RING: number = 2400

type Loop = {
	Tick: any,
	frames: Frames.Frames,
	cost: (beat: number) -> number, -- A Heartbeat's slice in units, by its number
}

-- A tick loop on a stand-in clock in a fresh environment, with one between stage costing what the loop's cost gives
local function newLoop(): Loop
	local globals: any = Environment.load(GLOBALS)
	local loop: Loop = {
		Tick = globals.require(globals.game:GetService("ReplicatedStorage").Packages.Tread.Server.Tick),
		frames = Frames.new(globals),
		cost = function (beat: number): number
			return beat
		end,
	}

	local clock: { now: number } = { now = 0 }
	local Tick: any = loop.Tick

	-- The tick loop's own environment, the one table the test environment gave it, holds the os it reads
	getfenv(Tick.start).os = {
		clock = function (): number
			return clock.now
		end,
	}

	Tick.start(RATE, CATCH_UP, {
		{
			name = "slices",
			between = true,
			run = function (_: number)
				clock.now += loop.cost(Tick.heartbeats().count) * UNIT
			end,
		},
	})

	return loop
end

-- The frame times in units, newest first, and the newest
local function read(loop: Loop): (string, number)
	local last: number, times: { number } = loop.Tick.frameTimes()
	local units: { number } = {}
	for _, seconds: number in times do
		table.insert(units, seconds / UNIT)
	end

	return table.concat(units, ","), last / UNIT
end

-- Whether a list read gives count times, from the newest Heartbeat's number down
local function counted(loop: Loop, count: number, newest: number): boolean
	local _, times: { number } = loop.Tick.frameTimes()
	if #times ~= count then
		return false
	end

	for index: number, seconds: number in times do
		if seconds / UNIT ~= newest - index + 1 then
			return false
		end
	end

	return true
end

return function (): (boolean, string | nil)
	-- 1) Five long Heartbeats keep the four whose deltas sum to exactly 10 s, newest first
	local long: Loop = newLoop()
	long.cost = function (beat: number): number
		return LONG_COSTS[beat] or LONGER_COST
	end

	for _ = 1, #LONG_COSTS do
		long.frames:run(LONG)
	end

	local got: string, last: number = read(long)
	if got ~= LONG_TIMES or last ~= LONG_COSTS[#LONG_COSTS] then
		return false, `Five Heartbeats of {LONG} s gave the frame times {got}, the last {last}, not {LONG_TIMES}`
	end

	-- 2) One longer than the window keeps itself alone
	long.frames:run(LONGER)

	got, last = read(long)
	if got ~= `{LONGER_COST}` or last ~= LONGER_COST then
		return false, `A Heartbeat of {LONGER} s gave the frame times {got}, the last {last}, not {LONGER_COST} alone`
	end

	-- 3) Short Heartbeats give 10 s of them, however many that is, newest first
	local short: Loop = newLoop()
	for _ = 1, SHORT_BEATS do
		short.frames:run(SHORT)
	end

	if not counted(short, SHORT_KEPT, SHORT_BEATS) then
		local _, times: { number } = short.Tick.frameTimes()
		return false, `{SHORT_BEATS} Heartbeats of {SHORT} s gave {#times} frame times, not the newest {SHORT_KEPT}`
	end

	-- 4) Past the ring's size, the ring's newest alone
	local shorter: Loop = newLoop()
	for _ = 1, SHORTER_BEATS do
		shorter.frames:run(SHORTER)
	end

	if not counted(shorter, RING, SHORTER_BEATS) then
		local _, times: { number } = shorter.Tick.frameTimes()
		return false,
			`{SHORTER_BEATS} Heartbeats of {SHORTER} s gave {#times} frame times, not the ring's newest {RING}`
	end

	return true, nil
end
