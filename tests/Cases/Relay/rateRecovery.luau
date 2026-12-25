--[[
    Baseline age follows the relay tick through wrap and skipped runs.
    The near tier keeps its 20 Hz aim when the relay runs at 30.
--]]

--!strict
local Recovery = require("../../Trials/RateRecovery")

local RATES: { { number } } = { { 20, 20 }, { 30, 20 }, { 30, 30 }, { 60, 30 } }
local WHOLE: number = 16
local X_CHANGE: number = 6
local AIM: number = 20
local SECONDS: number = 30

return function (): (boolean, string?)
	for _, pair in RATES do
		local result = Recovery.expiry(pair[1], pair[2])
		local label: string = `{pair[1]}/{pair[2]}`
		if result.lastAge ~= 31 or result.lastSize ~= X_CHANGE or result.lastError ~= 0 then
			return false, `{label} lost the oldest usable change across wrap`
		elseif result.expiredAge ~= 0 or result.expiredSize ~= WHOLE or result.expiredError ~= 0 then
			return false, `{label} kept an expired baseline across skipped ticks`
		elseif result.resumedAge ~= 2 or result.resumedSize ~= X_CHANGE or result.resumedError ~= 0 then
			return false, `{label} failed to reuse the acknowledged whole record`
		elseif result.delivered ~= AIM * SECONDS then
			return false, `{label} sent {result.delivered} near records in {SECONDS} seconds`
		end
	end
	return true, nil
end
