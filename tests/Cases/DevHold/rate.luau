--[[
    The hold's tick counter times a window's rate from its first tick to
    its last, the ticks after the first over the time between the reads
    that saw them, and gives 0 with under two ticks or no time between
--]]

--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")

local HOLD: string = "dev/Server/Hold.luau"
local CONFIG: string = "dev/Server/Config/Hold.luau"
local TOLERANCE: number = 1e-9 -- How far a rate may read from the one expected, for float error

-- One window's reads, each Tick.counts()'s ticks run and dropped and os.clock(), and the rate they give
type Window = { name: string, reads: { { number } }, rate: number }

local WINDOWS: { Window } = {
	{
		name = "A window whose first read, first tick, last tick and last read each come at a different time",
		reads = {
			{ 0, 0, 5 },
			{ 0, 0, 5.5 },
			{ 1, 0, 6 }, -- The first tick
			{ 11, 0, 6.5 },
			{ 41, 0, 8 }, -- The last
			{ 41, 0, 8.5 },
			{ 41, 0, 9 },
		},
		rate = 20, -- The 40 ticks after the first over the 2 s from 6 to 8
	},
	{
		name = "A window with one tick",
		reads = { { 5, 0, 1 }, { 5, 0, 1.1 }, { 6, 0, 1.2 }, { 6, 0, 1.3 } },
		rate = 0,
	},
	{
		name = "A window with no tick",
		reads = { { 5, 0, 1 }, { 5, 0, 2 } },
		rate = 0,
	},
	{
		name = "A window whose two ticks came at one read",
		reads = { { 5, 0, 1 }, { 7, 0, 2 }, { 7, 0, 3 } },
		rate = 0,
	},
}

return function (): (boolean, string | nil)
	local Hold: any = luau.load(fs.readFile(HOLD), { debugName = HOLD, environment = {} })()
	local gaps: number = luau.load(fs.readFile(CONFIG), { debugName = CONFIG, environment = {} })().gaps

	for _, window: Window in WINDOWS do
		local counter: any = Hold.counter(gaps)
		for _, read: { number } in window.reads do
			Hold.read(counter, read[1], read[2], read[3])
		end

		local rate: number = Hold.ticks(counter).rate
		if math.abs(rate - window.rate) > TOLERANCE then
			return false, `{window.name} read {rate} ticks a second, not {window.rate}`
		end
	end

	return true, nil
end
