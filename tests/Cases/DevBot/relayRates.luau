--[[
    The dev window's rates at 30 simulation and 20 relay ticks, with a
    worker round across reads and a completion without a new start
--]]

--!strict
local Window = require("../../Fixtures/DevStep/Window")

-- One simulation second, then a read before the last round lands and one after, neither with another tick
local FIRST: { [string]: number } = {
	steps = 30,
	opportunities = 20,
	starts = 19,
	completed = 17,
	dropped = 1,
	measured = 18,
	recordsSent = 180,
	recordsCut = 36,
	bytesOut = 1800,
	crowdRest = 54,
}

local LAST: { [string]: number } = {
	steps = 30,
	opportunities = 20,
	starts = 19,
	completed = 18,
	dropped = 1,
	measured = 19,
	recordsSent = 200,
	recordsCut = 37,
	bytesOut = 1880,
	crowdRest = 60,
}

local EXPECTED: { [string]: string } = {
	recordsSent = "10,20",
	recordsCut = "2,1",
	bytesOut = "100,80",
	crowdRest = "3,6",
	antiEspTests = "30",
	antiEspRays = "60",
}

return function (): (boolean, string | nil)
	local Run: any = Window.run()
	local rates: { [string]: { number } } = {}
	local before: { [string]: number } = {}
	for name: string in FIRST do
		before[name] = 0
	end

	-- Seven records and sixty bytes are already counted in the dispatching read
	local read: any = {
		ticks = 30,
		relaySkipped = 1,
		antiEspTests = 900,
		antiEspRays = 1800,
		recordsSent = 187,
		bytesOut = 1860,
	}
	Run.counts(read, rates, before, FIRST)
	if read.relayStarts ~= 19 or read.relayOpportunities ~= 20 or read.relayMeasured ~= 18 then
		return false, "The window confused relay runs, opportunities and measured runs"
	elseif read.relayCompleted ~= 17 or read.relayDropped ~= 1 or read.recordsSent ~= 187 or read.bytesOut ~= 1860 then
		return false, "The window lost a drop, a completion or part of the raw counts"
	end

	Run.counts({ ticks = 0, relaySkipped = 0 }, rates, FIRST, FIRST)
	local finish: any = { ticks = 0, relaySkipped = 0, recordsSent = 13, bytesOut = 20 }
	Run.counts(finish, rates, FIRST, LAST)
	if finish.relayStarts ~= 0 or finish.relayCompleted ~= 1 or finish.relayMeasured ~= 1 then
		return false, "A finish counted as a start, or a read with no ticks lost its completion"
	elseif finish.measuredRecordsSent ~= 20 or finish.measuredBytesOut ~= 80 then
		return false, "The stored read missed the work from the dispatch"
	end

	local replay: { [string]: { number } } = {}
	Run.counts(read, replay)
	Run.counts(finish, replay)
	for name: string, expected: string in EXPECTED do
		local got: string = table.concat(rates[name] or {}, ",")
		if got ~= expected then
			return false, `{name} read as {got} over the intervals, expected {expected}`
		elseif table.concat(replay[name] or {}, ",") ~= expected then
			return false, `The stored reads did not reproduce {name}`
		end
	end

	return true, nil
end
