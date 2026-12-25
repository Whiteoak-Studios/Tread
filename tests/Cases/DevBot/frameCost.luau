--[[
    A wrapped ring keeps zero work and the order of two adjacent late
    frames and one alone. A later gap cannot join two separate streaks
--]]

--!strict
local Window = require("../../Fixtures/DevStep/Window")

local LABEL: string = "Bots S3 seed 1"
local LINE: number = 3 -- The pooled line after the server's and the one by place
local CLOSE: number = 1e-9 -- Rounding from seconds to milliseconds
local DEADLINE: number = 1 / 60

return function (): (boolean, string?)
	local Run: any = Window.run()
	local taken: any = Window.taken()
	local readout: any = { times = {}, flags = {}, bots = {}, through = 2, lost = 0 }
	taken.readout = readout

	-- From slot three, 0, 18, 19, 1, 21 ms after the bots, then exactly the budget
	local beats: any = {
		times = { 0.023, DEADLINE, 0, 0.018, 0.019, 0.001 },
		flags = { 0, 0, 0, 1, 0, 0 },
		held = 6,
		head = 2,
		count = 8,
	}

	local bots: any = { times = { 0.002 }, beats = { 7 }, held = 1, head = 1 }
	Run.takeBeats(readout, beats, bots)
	local line: string = Run.lines(LABEL, taken)[LINE]
	local figures: any = Run.figures(taken)
	local mean: number = (59 + 1000 / 60) / 6
	if figures.pooledCount ~= 6 or figures.pooledLost ~= 0 or math.abs(figures.pooledMean - mean) > CLOSE then
		return false, `Count or mean was wrong in {line}`
	elseif figures.pooledOver ~= 3 or figures.pooledLongest ~= 2 or math.abs(figures.pooledMax - 21) > CLOSE then
		return false, `The isolated overrun joined a streak or the maximum included bots in {line}`
	elseif not string.find(line, "mean/max ms 12.611/21.000, 3 past 1/60 s, longest 2", 1, true) then
		return false, `The line and figures differ in {line}`
	end

	-- A single late frame, a lost frame, then two late frames
	readout = { times = { 0.021 }, flags = { 0 }, bots = { 0 }, through = 1, lost = 0 }
	taken.readout = readout
	Run.takeBeats(readout, { times = { 0.018, 0.019 }, flags = { 0, 0 }, held = 2, head = 2, count = 4 }, nil)
	figures = Run.figures(taken)
	line = Run.lines(LABEL, taken)[LINE]
	if figures.pooledLongest ~= 2 or figures.pooledLost ~= 1 or not string.find(line, "incomplete", 1, true) then
		return false, `The gap did not break the streak and mark the read incomplete in {line}`
	end

	return true, nil
end
