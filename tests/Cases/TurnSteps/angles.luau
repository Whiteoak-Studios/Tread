--[[
    The shortest signed arcs carry their remainder through jitter
    and wrap. Both half-turn ties go right. A burst discards only
    the oldest waiting steps, at most four remaining.
--]]

--!strict
local TurnRig = require("../../Trials/TurnRig")

local SLOT: number = 7

return function (): (boolean, string | nil)
	local test: any = TurnRig.new(TurnRig.pair())
	local rigs: any = test.rigs
	local state: any = test.checkout(SLOT)
	local function look(degrees: number)
		test.frame(SLOT, state, degrees)
	end

	look(337.5)
	local steps: any = rigs._slots[SLOT].animated.steps
	for _ = 1, 30 do
		look(0.1)
		look(359.9)
	end
	look(0)
	assert(steps.remainder == 4096 and not steps.active, "Jitter around the wrap lost the partial turn")
	look(33.75)
	assert(steps.remainder == 2048 and steps.active == steps.left, "The first left crossing lost its remainder")
	look(-22.5)
	assert(
		steps.remainder == 0 and #steps.waiting == 1 and not steps.waiting[1],
		"Reversing lost the waiting right step"
	)
	look(67.5)
	assert(#steps.waiting == 3 and steps.waiting[2] and steps.waiting[3], "Two more left steps are due")
	look(-22.5)
	assert(
		#steps.waiting == 4 and steps.overflow == 1 and steps.active == steps.left,
		"A full queue must preserve the playing clip"
	)
	assert(
		steps.waiting[1] and steps.waiting[2] and not steps.waiting[3] and not steps.waiting[4],
		"The oldest unplayed step was not dropped first"
	)

	for _, tie: number in { -180, 180 } do
		test.Steps.clear(rigs, SLOT)
		look(0)
		look(tie)
		assert(
			steps.active == steps.right and #steps.waiting == 3 and steps.remainder == 0,
			"A half turn must play four right steps"
		)
	end

	test.Steps.clear(rigs, SLOT)
	steps.threshold = 1
	local before: number = steps.overflow
	look(0)
	look(180)
	assert(
		#steps.waiting == 3 and steps.overflow - before == 32768 - 4,
		"Overflow must count every excess yaw crossing"
	)
	rigs:release(SLOT)
	assert(steps.overflow == 0, "Overflow leaked to a new life")
	rigs:destroy()
	return true, nil
end
