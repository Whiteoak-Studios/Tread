--[[
    The gap reveals a current position and three from behind the ridge.
    Returning to cover still sends positions through the one second hold,
    a disclosure even when every tested ray meets the ridge
--]]

--!strict
local RidgeRelay = require("../../Fixtures/AntiEsp/RidgeRelay")

local GAP: number = 24 -- Target Z, so the head ray crosses the crest at Z 12, inside the gap
local COVER: number = 0
local BOTH: number = 12 -- Six hits each way

return function (): (boolean, string | nil)
	local s: RidgeRelay.RidgeRelay = RidgeRelay.new()
	RidgeRelay.check(s, 0, { reason = "Untested", current = 0, past = 0 })
	for _, now: number in { 0.05, 0.1, 0.15, 0.2, 0.25 } do
		RidgeRelay.check(s, now, { reason = "Hidden", current = 0, past = 0 })
		if s.hits ~= BOTH then
			return false, `The ridge blocked {s.hits} rays at {now} s`
		end
	end

	RidgeRelay.move(s, GAP)
	RidgeRelay.check(s, 0.5, { reason = "Clear", current = 1, past = 3, reveals = 1, z = GAP })

	RidgeRelay.move(s, COVER)
	for _, now: number in { 1, 1.5 } do
		RidgeRelay.check(s, now, { reason = "Hold", current = 1, past = 0 })
		if s.hits ~= BOTH then
			return false, `The hold sent through {s.hits} hits at {now} s`
		end
	end

	RidgeRelay.check(s, 2, { reason = "Hidden", current = 0, past = 0, hides = 1 })
	if s.server:stats().antiEspFailOpens ~= 0 then
		return false, "A fail-open disturbed the hold check"
	end

	return true, nil
end
