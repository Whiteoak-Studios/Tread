--[[
    A burst of turns never moves a root without a playing clip. The
    discarded steps' signed yaw goes to the surviving grants
--]]

--!strict
local TurnRig = require("../../Trials/TurnRig")

local SLOT: number = 7

return function (): (boolean, string | nil)
	local test: any = TurnRig.new(TurnRig.pair())
	local rigs: any = test.rigs
	local state: any = test.checkout(SLOT, true)
	local entry: any = rigs._slots[SLOT]
	local function frame(degrees: number, expected: number)
		test.frame(SLOT, state, degrees)
		TurnRig.check(entry, expected, degrees)
		TurnRig.check(rigs._copy, expected, degrees)
	end

	frame(0, 0)
	frame(45, 0)
	local steps: any = entry.animated.steps
	steps.left.TimePosition = 0.5
	frame(180, 22.5)
	frame(270, 22.5)
	assert(steps.overflow == 1 and #steps.waiting == 4, "A dropped step displaced the active one")
	steps.left.finish()
	frame(270, 45)

	for i: number = 1, 4 do
		assert(steps.active == steps.left, "The excess turned a left clip right")
		steps.left.TimePosition = 0.5
		frame(270, 45 + (i - 0.5) * 56.25)
		steps.left.finish()
		frame(270, 45 + i * 56.25)
	end
	assert(not steps.active and steps.skipped == 0, "Drained steps left a permanent yaw offset")
	frame(285, 270)

	-- Four left grants dropped while paused leave a half-turn tie to resolve
	test.Steps.clear(rigs, SLOT)
	rigs:setSpeed(0)
	frame(0, 0)
	frame(135, 0)
	frame(270, 0)
	frame(360, 0)
	assert(not steps.active and #steps.waiting == 4, "A paused burst changed the grant count")
	rigs:setSpeed(1)
	frame(360, 0)
	for i: number = 1, 4 do
		steps.left.TimePosition = 0.5
		frame(360, i * 90 - 45)
		steps.left.finish()
		frame(360, i * 90)
	end
	assert(not steps.active and steps.skipped == 0, "A full circle left turn debt")
	rigs:destroy()
	return true, nil
end
