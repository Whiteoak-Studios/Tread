--[[
    Even a healthy provider cannot prevent the current timeout disclosing
    a previously blocked player when the slice has no room for rechecks.
    Recovery hides it at once without granting a hold
--]]

--!strict
local RidgeRelay = require("../../Fixtures/AntiEsp/RidgeRelay")

local EMPTY: number = 0 -- Seconds left to drain the due pairs
local PAIRS: number = 2 -- Both directions

return function (): (boolean, string | nil)
	local s: RidgeRelay.RidgeRelay = RidgeRelay.new()
	local AntiEsp: any = s.rig:require(s.rig.tread.Server.AntiEsp)
	RidgeRelay.check(s, 0, { reason = "Untested", current = 0, past = 0 })
	RidgeRelay.check(s, 0, { reason = "Hidden", current = 0, past = 0 })
	s.server:stats()

	-- Exhaust the slice on both sides of the timeout, preserving its clock
	local run: any = AntiEsp.run
	AntiEsp.run = function (_: number, now: number, tick: number?)
		run(EMPTY, now, tick)
	end

	for _, now: number in { 0.05, 0.1, 0.15 } do
		RidgeRelay.check(s, now, { reason = "Hidden", current = 0, past = 0 })
		if s.calls ~= 0 then
			return false, `The starved slice queried the ridge at {now} s`
		end
	end
	RidgeRelay.check(s, 0.16, { reason = "FailOpen", current = 1, past = 3, reveals = 1 })
	AntiEsp.run = run

	local expired: any = s.server:stats()
	if s.calls ~= 0 or expired.antiEspTests ~= 0 or expired.antiEspFailOpens ~= PAIRS then
		return false, "The timeout did not follow a starved slice in both directions"
	end

	RidgeRelay.check(s, 0.2, { reason = "Hidden", current = 0, past = 0, hides = 1 })
	if s.hits == 0 then
		return false, "Recovery did not retest the ridge"
	end

	return true, nil
end
