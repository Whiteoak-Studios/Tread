--[[
    One shared queue plays L, L, R, R through a fast reversal. Its
    completion waits for another grant. A paused step resumes on both
    rigs and the foot layer returns when the last step ends.
--]]

--!strict
local TurnRig = require("../../Trials/TurnRig")

local SLOT: number = 7

return function (): (boolean, string | nil)
	local test: any = TurnRig.new(TurnRig.pair(), 1)
	local rigs: any = test.rigs
	local state: any = test.checkout(SLOT, true)
	test.frame(SLOT, state, 0)
	local world: any = rigs._slots[SLOT].animated
	local copy: any = rigs._copy.animated
	local steps: any = world.steps
	local mirror: any = copy.steps
	assert(
		world.planted and copy.planted and not steps.active and not mirror.active,
		"An initial observation disturbed the feet"
	)
	test.pose(SLOT, state, 45)
	assert(#steps.waiting == 1 and steps.active == nil, "A switch played before the frame grant")
	rigs:frame()
	assert(not world.planted and not copy.planted, "A turn competed with the foot layer")
	test.frame(SLOT, state, 90)
	test.frame(SLOT, state, 0)
	assert(#steps.waiting == 3 and #mirror.waiting == 0, "The queue was duplicated or lost steps")
	rigs:setSpeed(0)
	assert(steps.active.speed == 0 and mirror.active.speed == 0, "Pause did not hold both copies")
	rigs:setSpeed(0.5)
	assert(steps.active.speed == 0.5 and mirror.active.speed == 0.5, "A copy resumed at the wrong speed")

	for _, side: string in { "left", "left", "right", "right" } do
		assert(
			steps.active == steps[side] and mirror.active == mirror[side],
			"The mirrors disagreed on direction or order"
		)
		assert(
			steps.active.speed == 0.5 and not world.planted and not copy.planted,
			"A step lost its speed or planting exclusion"
		)
		steps.active.finish()
		assert(not steps.active and not mirror.active, "A completion started the next step outside the grant")
		test.frame(SLOT, state, 0)
	end

	assert(
		steps.left.plays == 2 and mirror.right.plays == 2 and not steps.active,
		"A reversal replayed or missed a crossing"
	)
	assert(
		steps.remainder == 0 and #steps.waiting == 0 and world.planted and copy.planted,
		"Draining the queue failed to restore both foot layers"
	)
	rigs:destroy()
	return true, nil
end
