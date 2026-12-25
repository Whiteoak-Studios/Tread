--[[
    A failed provider cannot settle a held pair. Without a new verdict
    the old hold keeps sending through cover even past one second, until
    a successful retry finally hides the target
--]]

--!strict
local RidgeRelay = require("../../Fixtures/AntiEsp/RidgeRelay")

local GAP: number = 24 -- The crest crossing lies in the gap
local COVER: number = 0

return function (): (boolean, string | nil)
	local s: RidgeRelay.RidgeRelay = RidgeRelay.new()
	RidgeRelay.check(s, 0, { reason = "Untested", current = 0, past = 0 })
	RidgeRelay.move(s, GAP)
	RidgeRelay.check(s, 0.5, { reason = "Clear", current = 1, past = 1, reveals = 1, z = GAP })
	RidgeRelay.move(s, COVER)
	RidgeRelay.check(s, 1, { reason = "Hold", current = 1, past = 0 })
	s.server:stats()

	s.ready = false
	for _, now: number in { 1.5, 2 } do
		RidgeRelay.check(s, now, { reason = "Hold", current = 1, past = 0 })
		if s.calls == 0 then
			return false, `No retry for the unavailable ridge at {now} s`
		end
	end
	local waiting: any = s.server:stats()
	if waiting.antiEspTests ~= 0 or waiting.antiEspFailOpens ~= 0 then
		return false, "A failed retry settled the hold or counted as a fail-open"
	end

	s.ready = true
	RidgeRelay.check(s, 2.05, { reason = "Hidden", current = 0, past = 0, hides = 1 })
	if s.hits == 0 then
		return false, "The recovered provider did not block the held pair"
	end

	return true, nil
end
