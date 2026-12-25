--[[
    Team changes during play grant and revoke the actual records a player
    gets across the ridge. A new life starts without that grant and only
    its own history can follow a new grant
--]]

--!strict
local RidgeRelay = require("../../Fixtures/AntiEsp/RidgeRelay")

local RED: number = 7
local BLUE: number = 8

-- A grant does not erase a previous clear verdict. On revocation, record the stale send and subsequent hold
local function previouslyClear()
	local s: RidgeRelay.RidgeRelay = RidgeRelay.new()
	local gap: number = 24
	local cover: number = 0
	RidgeRelay.check(s, 0, { reason = "Untested", current = 0, past = 0 })
	RidgeRelay.move(s, gap)
	RidgeRelay.check(s, 0.5, { reason = "Clear", current = 1, past = 1, reveals = 1, z = gap })

	s.target:setTeam(RED)
	s.watching:setTeam(RED)
	RidgeRelay.move(s, cover)
	RidgeRelay.check(s, 0.55, { reason = "Teammate", current = 1, past = 0 })
	s.target:setTeam(nil)
	RidgeRelay.check(s, 0.6, { reason = "Clear", current = 1, past = 0 })
	assert(s.calls == 0, "The first send after revocation reused no prior verdict")
	RidgeRelay.check(s, 1, { reason = "Hold", current = 1, past = 0 })
	RidgeRelay.check(s, 1.5, { reason = "Hold", current = 1, past = 0 })
	RidgeRelay.check(s, 2, { reason = "Hidden", current = 0, past = 0, hides = 1 })
end

return function (): (boolean, string | nil)
	previouslyClear()
	local s: RidgeRelay.RidgeRelay = RidgeRelay.new()
	s.watching:setTeam(RED)
	s.target:setTeam(RED)
	RidgeRelay.check(s, 0, { reason = "Teammate", current = 1, past = 0, reveals = 1 })
	if s.calls ~= 0 then
		return false, "The teammate spawn queried the ridge"
	end

	s.target:setTeam(BLUE)
	RidgeRelay.check(s, 0.05, { reason = "Untested", current = 0, past = 0, hides = 1 })
	for _, now: number in { 0.1, 0.15, 0.2, 0.25 } do
		RidgeRelay.check(s, now, { reason = "Hidden", current = 0, past = 0 })
		if s.hits == 0 then
			return false, `The ridge was not tested at {now} s`
		end
	end

	s.watching:setTeam(BLUE)
	RidgeRelay.check(s, 0.3, { reason = "Teammate", current = 1, past = 3, reveals = 1 })
	s.watching:setTeam(nil)
	RidgeRelay.check(s, 0.35, { reason = "Hidden", current = 0, past = 0, hides = 1 })
	RidgeRelay.check(s, 0.4, { reason = "Hidden", current = 0, past = 0 })
	s.watching:setTeam(BLUE)
	RidgeRelay.check(s, 0.45, { reason = "Teammate", current = 1, past = 3, reveals = 1 })

	RidgeRelay.respawn(s)
	RidgeRelay.check(s, 0.5, { reason = "Untested", current = 0, past = 0, hides = 1 })
	RidgeRelay.check(s, 0.55, { reason = "Hidden", current = 0, past = 0 })
	s.target:setTeam(BLUE)
	RidgeRelay.check(s, 0.6, { reason = "Teammate", current = 1, past = 2, reveals = 1 })

	s.rig.mock:leave(s.viewer)
	RidgeRelay.check(s, 0.65, { reason = "Untested", current = 0, past = 0 })
	if #s.rig:reportedFor("departed", s.viewer) ~= 0 or #s.blocks ~= 0 then
		return false, "The server kept sending to the departed player"
	end

	return true, nil
end
