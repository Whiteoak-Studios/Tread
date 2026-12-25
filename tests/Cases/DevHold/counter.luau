--[[
    The hold's tick counter counts a window's gaps between ticks by their
    Heartbeats, its frames that ran two ticks or more and its dropped
    ticks, keeps its gaps a plain JSON array and prints them in one line
--]]

--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local serde = require("@lune/serde")

local HOLD: string = "dev/Server/Hold.luau"
local CONFIG: string = "dev/Server/Config/Hold.luau"
local START: number = 10 -- os.clock() at the window's first read, in seconds
local FRAME: number = 1 / 60 -- Seconds from one read to the next
local TOLERANCE: number = 1e-9 -- How far the rate may read from the one expected, for float error

-- Tick.counts()'s ticks run and dropped at each read, the first only setting where the window starts
local READS: { { number } } = {
	{ 100, 7 },
	{ 100, 7 }, -- Frame 1
	{ 101, 7 }, -- Frame 2, the first tick
	{ 101, 7 },
	{ 101, 7 },
	{ 102, 7 }, -- Frame 5, 3 after the last tick
	{ 103, 7 }, -- Frame 6, 1 after
	{ 103, 7 },
	{ 104, 7 }, -- Frame 8, 2 after
	{ 104, 7 },
	{ 104, 7 },
	{ 104, 7 },
	{ 105, 7 }, -- Frame 12, 4 after
	{ 105, 7 },
	{ 105, 7 },
	{ 105, 7 },
	{ 105, 7 },
	{ 107, 8 }, -- Frame 17, 5 after, with two ticks and one dropped
	{ 107, 8 },
	{ 107, 8 },
	{ 107, 8 },
	{ 107, 8 },
	{ 107, 8 },
	{ 107, 8 },
	{ 108, 8 }, -- Frame 24, 7 after
	{ 110, 9 }, -- Frame 25, 1 after, with two ticks and one dropped, the last tick
	{ 110, 9 },
	{ 110, 9 }, -- Frame 27
}

local FRAMES: number = 27 -- Every read after the first
local TICKS: number = 10 -- 110 less the 100 the first read saw
local GAPS: { number } = { 2, 1, 1, 1, 2 } -- 1 Heartbeat at frames 6 and 25, 2 at 8, 3 at 5, 4 at 12, longer at 17 and 24
local DOUBLED: number = 2 -- Frames 17 and 25
local DROPPED: number = 2 -- 9 less the 7 the first read saw
local RATE: number = 540 / 23 -- The 9 ticks after the first over frames 2 to 25, 23 frames of 1/60 s
local JSON_GAPS: string = `"gaps":[2,1,1,1,2]`
local LINE: string =
	"10 ticks in 27 frames, 23.478 a second first to last; Heartbeats between ticks 1: 2, 2: 1, 3: 1, 4: 1, longer: 2; 2 frames ran two or more, 2 dropped"

--[[
    A dev module loaded fresh, with nothing in its scope but Lune's globals
--]]

local function load(path: string): any
	return luau.load(fs.readFile(path), { debugName = path, environment = {} })()
end

return function (): (boolean, string | nil)
	local Hold: any = load(HOLD)
	local counter: any = Hold.counter(load(CONFIG).gaps)

	for index: number, read: { number } in READS do
		Hold.read(counter, read[1], read[2], START + (index - 1) * FRAME)
	end

	local ticks: any = Hold.ticks(counter)
	if ticks.frames ~= FRAMES or ticks.ticks ~= TICKS then
		return false, `The counter saw {ticks.ticks} ticks in {ticks.frames} frames, not {TICKS} in {FRAMES}`
	elseif ticks.doubled ~= DOUBLED or ticks.dropped ~= DROPPED then
		return false, `It counted {ticks.doubled} frames with two ticks and {ticks.dropped} dropped`
	elseif #ticks.gaps ~= #GAPS then
		return false, `It kept {#ticks.gaps} gap sizes, not {#GAPS}`
	end

	for size: number, count: number in GAPS do
		if ticks.gaps[size] ~= count then
			return false, `It counted {ticks.gaps[size]} gaps at size {size}, not {count}`
		end
	end

	if math.abs(ticks.rate - RATE) > TOLERANCE then
		return false, `It read {ticks.rate} ticks a second, not {RATE}`
	end

	local json: string = serde.encode("json", ticks)
	if not string.find(json, JSON_GAPS, 1, true) then
		return false, `Its JSON read {json}, with no {JSON_GAPS}`
	end

	local line: string = Hold.line(ticks)
	if line ~= LINE then
		return false, `Its line read "{line}"`
	end

	return true, nil
end
