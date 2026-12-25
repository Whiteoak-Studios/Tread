--[[
    A provider failing after a confirmed ridge hit stays unresolved while
    the hidden pair retries. The existing timeout sends a current record
    and three older ones through cover until the provider recovers
--]]

--!strict
local RidgeRelay = require("../../Fixtures/AntiEsp/RidgeRelay")

local PAIRS: number = 2 -- The player and bot in both directions

return function (): (boolean, string | nil)
	local s: RidgeRelay.RidgeRelay = RidgeRelay.new()
	RidgeRelay.check(s, 0, { reason = "Untested", current = 0, past = 0 })
	RidgeRelay.check(s, 0, { reason = "Hidden", current = 0, past = 0 })
	s.server:stats()
	s.ready = false

	for _, now: number in { 0.05, 0.1, 0.15 } do
		RidgeRelay.check(s, now, { reason = "Hidden", current = 0, past = 0 })
		if s.calls < PAIRS then
			return false, `The ridge had only {s.calls} retries at {now} s`
		end
	end
	local waiting: any = s.server:stats()
	if waiting.antiEspTerrainCalls ~= PAIRS * 3 or waiting.antiEspTerrainFailures ~= PAIRS * 3 then
		return false, "Every failed direction should be retried once per slice"
	elseif waiting.antiEspTerrainHits ~= 0 or waiting.antiEspRays ~= 0 then
		return false, "The unavailable ridge gave a hit or fell through to the engine"
	elseif waiting.antiEspTests ~= 0 or waiting.antiEspFailOpens ~= 0 then
		return false, "A failed query settled a verdict or failed open within 150 ms"
	end

	RidgeRelay.check(s, 0.16, { reason = "FailOpen", current = 1, past = 3, reveals = 1 })
	RidgeRelay.check(s, 0.2, { reason = "FailOpen", current = 1, past = 0 })
	local expired: any = s.server:stats()
	if expired.antiEspFailOpens ~= PAIRS or expired.antiEspTests ~= 0 then
		return false, `After expiry, {expired.antiEspFailOpens} fail-opens and {expired.antiEspTests} results`
	end

	s.ready = true
	RidgeRelay.check(s, 0.25, { reason = "Hidden", current = 0, past = 0, hides = 1 })
	if s.hits == 0 or s.server:stats().antiEspHidden ~= PAIRS then
		return false, "The first recovered slice did not hide both directions"
	end

	return true, nil
end
