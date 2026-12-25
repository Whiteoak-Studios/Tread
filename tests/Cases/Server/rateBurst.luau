--[[
    Actual Moves through Volt at steady pace and after a stalled frame
    fit the token bucket, while a whole backlog can exhaust the burst.
--]]

--!strict
local Recovery = require("../../Trials/RateRecovery")

local RATES: { { number } } = { { 20, 20 }, { 30, 20 }, { 30, 30 }, { 60, 30 } }
local BURST: number = 60
local RATE: number = 35
local SECONDS: number = 30
local BACKLOG: number = 3

return function (): (boolean, string?)
	for _, pair in RATES do
		local simulation, relay = pair[1], pair[2]
		local result = Recovery.burst(simulation, relay)
		local label: string = `{simulation}/{relay}`
		if
			result.normalAttempts ~= SECONDS * relay
			or result.normal ~= 0
			or result.packet ~= 0
			or result.steadyBytes <= 0
		then
			return false, `{label} lost an ordinary Move`
		elseif result.catchup ~= 0 or result.backlog ~= math.max(0, BACKLOG * relay - BURST) then
			return false, `{label} dropped {result.catchup} in catch-up and {result.backlog} in a burst`
		elseif result.afterSecond ~= 1 or result.afterTwo ~= 0 then
			return false, `{label} failed to refill at {RATE} Moves per second under the burst limit`
		end
	end
	return true, nil
end
