--[[
    With a 60 Hz frame source only the 20 Hz simulation has the three
    quiet frames the split needs. Every finish precedes the next decode.
--]]

--!strict
local schedule = require("../../Trials/RateSchedule")

local RATES: { { number } } = { { 20, 20 }, { 30, 20 }, { 30, 30 }, { 60, 30 } }
local FRAMES: number = 180
local SECONDS: number = 3
local WORKERS: number = 4
local CALM: number = 3 -- Whole ticks first, when the rest can defer
local STALLS: boolean = false

return function (): (boolean, string?)
	for _, pair in RATES do
		local simulation, relay = pair[1], pair[2]
		local trace = schedule(simulation, relay, STALLS)
		local due: number = SECONDS * relay
		local label: string = `{simulation}/{relay}`
		local split: number = simulation == 20 and due - CALM or 0
		if
			trace.frames ~= FRAMES
			or trace.steps ~= simulation * SECONDS
			or trace.maxDebt ~= 0
			or trace.catchup ~= 0
		then
			return false, `{label} did not keep up with the clock`
		elseif trace.split ~= split or trace.dispatched ~= due or trace.workerCalls ~= WORKERS * due then
			return false, `{label} dispatched {trace.dispatched}, deferred {trace.split}, workers {trace.workerCalls}`
		elseif trace.owner ~= due or trace.lateOwner ~= 0 or trace.polls ~= due or trace.waiting ~= 0 then
			return false, `{label} owners or polls missed their frame`
		elseif trace.finished ~= due or trace.unfinished ~= 0 or trace.unsettled ~= 0 or trace.errors ~= 0 then
			return false, `{label} did not finish every round before the next decode`
		end
	end
	return true, nil
end
