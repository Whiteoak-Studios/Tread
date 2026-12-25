--[[
    The limiter's histogram reads a percent at the upper edge of the first bin
    whose count so far reaches its rank, never past the exact maximum, and
    counts a reading past its top bin apart
--]]

--!strict
local Rig = require("../../Fixtures/DevLimiter/Rig")

local WIDTH: number = 0.01
local BINS: number = 10 -- So the top bin's upper edge is 0.1
local READINGS: { number } = { 0.027, 0.012, 0.044, 0.013, 0.041 } -- In bins 3, 2, 5, 2 and 5
local MAX: number = 0.044
local PAST: number = 0.25 -- Past the top bin
local TOLERANCE: number = 1e-9

-- Each percent and what it reads over READINGS, the rank the percent of 5 rounded up
local EXPECTED: { { number } } = {
	{ 20, 0.02 }, -- Rank 1, in bin 2
	{ 40, 0.02 }, -- Rank 2 exactly, which bin 2 already reaches
	{ 41, 0.03 }, -- Rank 3, in bin 3
	{ 50, 0.03 },
	{ 99, MAX }, -- Rank 5, in bin 5, whose upper edge of 0.05 is past the maximum
}

-- And over READINGS with PAST, the rank the percent of 6 rounded up
local EXPECTED_PAST: { { number } } = {
	{ 50, 0.03 }, -- Rank 3, in bin 3
	{ 83, 0.05 }, -- Rank 5, bin 5's upper edge, now under the maximum
	{ 99, PAST }, -- Rank 6, past the top bin
}

-- Why a percent reads other than expected, or nil when each reads as expected
local function mismatch(histogram: any, expected: { { number } }, label: string): string?
	for _, entry: { number } in expected do
		local read: number = histogram:percentile(entry[1])
		if math.abs(read - entry[2]) > TOLERANCE then
			return `p{entry[1]} {label} read {read}, not {entry[2]}`
		end
	end

	return nil
end

return function (): (boolean, string | nil)
	local Histogram: any = Rig.new().histogram

	local empty: any = Histogram.new(WIDTH, BINS)
	if empty:percentile(50) ~= 0 or empty:max() ~= 0 or empty:count() ~= 0 or empty:overflow() ~= 0 then
		return false, "An empty histogram should read 0 for each figure"
	end

	local zero: any = Histogram.new(WIDTH, BINS)
	zero:add(0)
	if zero:count() ~= 1 or zero:percentile(50) ~= 0 then
		return false, `A reading of 0 should count in the first bin and read 0, not {zero:percentile(50)}`
	end

	local histogram: any = Histogram.new(WIDTH, BINS)
	for _, reading: number in READINGS do
		histogram:add(reading)
	end

	local wrong: string? = mismatch(histogram, EXPECTED, "over 5 readings")
	if wrong then
		return false, wrong
	end

	if histogram:count() ~= #READINGS or histogram:overflow() ~= 0 or histogram:max() ~= MAX then
		return false,
			`5 readings should count 5, 0 of them past the top bin, with a maximum of {MAX}, not {histogram:count()}, {histogram:overflow()} and {histogram:max()}`
	end

	histogram:add(PAST)

	wrong = mismatch(histogram, EXPECTED_PAST, "with one past the top bin")
	if wrong then
		return false, wrong
	end

	if histogram:count() ~= #READINGS + 1 or histogram:overflow() ~= 1 or histogram:max() ~= PAST then
		return false,
			`One reading past the top bin should count 6, 1 of them past it, with a maximum of {PAST}, not {histogram:count()}, {histogram:overflow()} and {histogram:max()}`
	end

	return true, nil
end
