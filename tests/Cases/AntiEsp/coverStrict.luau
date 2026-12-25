--[[
    Replay the ridge disclosures under a test-only policy. Check both the
    relay's sent set and the records Volt actually delivers after each edit.
--]]

--!strict
local RidgeRelay = require("../../Fixtures/AntiEsp/RidgeRelay")
local StrictCover = require("../../Fixtures/AntiEsp/StrictCover")

local function trial(starved: boolean)
	local s: RidgeRelay.RidgeRelay = RidgeRelay.new()
	local strict = StrictCover.install(s.rig)
	local anti: any = s.rig:require(s.rig.tread.Server.AntiEsp)
	local check = RidgeRelay.check
	local hidden = { reason = "Hidden", current = 0, past = 0 }
	local hide = { reason = "Hidden", current = 0, past = 0, hides = 1 }
	local reveal = { reason = "Clear", current = 1, past = 0, reveals = 1, z = 24 }
	local function edit()
		s.server:occlusionChanged(nil, nil)
		strict.invalidate()
	end

	check(s, 0, { reason = "Untested", current = 0, past = 0 })
	check(s, 0, hidden)
	local run: any = anti.run
	if starved then
		anti.run = function (_: number, now: number, tick: number?)
			run(0, now, tick)
		end
	else
		s.ready = false
	end
	edit()
	for _, at: number in { 0.05, 0.1, 0.15, 0.16, 0.2 } do
		check(s, at, hidden)
		assert((s.calls == 0) == starved)
	end
	anti.run = run
	s.ready = true
	check(s, 0.25, hidden)
	RidgeRelay.move(s, 24)
	edit()
	check(s, 0.5, reveal)

	RidgeRelay.move(s, 0)
	edit()
	check(s, 0.55, hide)
	s.ready = false
	for _, at: number in { 1, 1.5, 2 } do
		check(s, at, hidden)
	end
	s.ready = true
	RidgeRelay.move(s, 24)
	edit()
	check(s, 2.05, reveal)
	s.target:setTeam(7)
	s.watching:setTeam(7)
	RidgeRelay.move(s, 0)
	check(s, 2.1, { reason = "Teammate", current = 1, past = 0 })
	s.target:setTeam(nil)
	strict.invalidate()
	check(s, 2.15, hide)
	check(s, 2.2, hidden)
	assert(s.server:stats().antiEspFailOpens == 0)
end

return function (): (boolean, string?)
	trial(false)
	trial(true)
	return true, nil
end
