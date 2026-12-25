--[[
    A late round and a timeout force catch-up and drops. The server must
    account for every step and opportunity and keep its next decode parked.
--]]

--!strict
local schedule = require("../../Trials/RateSchedule")

local RATES: { { number } } = { { 20, 20 }, { 30, 20 }, { 30, 30 }, { 60, 30 } }
local SECONDS: number = 4.5 -- Four seconds of frames, a half-second stall
local FRAMES: number = 240
local POLLS: number = 8 -- One delayed round before the separate one-second timeout
local STALLS: boolean = true

return function (): (boolean, string?)
	for _, pair in RATES do
		local simulation, relay = pair[1], pair[2]
		local trace = schedule(simulation, relay, STALLS)
		local label: string = `{simulation}/{relay}`
		if
			trace.frames ~= FRAMES
			or trace.steps + trace.dropped ~= simulation * SECONDS
			or trace.catchup == 0
			or trace.dropped == 0
		then
			return false, `{label} did not charge the frame stall to the accumulator`
		elseif trace.maxDebt < 1 or trace.waiting < POLLS or trace.longest < 60 or trace.discarded ~= 1 then
			return false, `{label} missed delayed polls or timeout, discarded {trace.discarded}`
		elseif
			trace.steps * relay // simulation ~= trace.opportunities
			or trace.opportunities ~= trace.dispatched + trace.skipped
		then
			return false, `{label} did not account for each skipped relay`
		elseif trace.finished + trace.discarded ~= trace.dispatched or trace.released ~= trace.dispatched then
			return false, `{label} released {trace.released} of {trace.dispatched} rounds`
		elseif trace.unfinished ~= 0 or trace.unsettled ~= 0 or trace.lateOwner ~= 0 or trace.errors ~= 0 then
			return false, `{label} crossed a worker boundary before the finish or timeout`
		end
	end
	return true, nil
end
