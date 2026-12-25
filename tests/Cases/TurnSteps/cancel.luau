--[[
    Movement, losing detail, a landing, a discontinuity or a hide
    cancels idle steps. An old Ended from a reused track cannot
    release the new life.
--]]

--!strict
local TurnRig = require("../../Trials/TurnRig")

local SLOT: number = 7

return function (): (boolean, string | nil)
	local test: any = TurnRig.new(TurnRig.pair())
	local rigs: any = test.rigs
	local state: any = test.checkout(SLOT)
	local function frame(degrees: number, distance: number?)
		test.frame(SLOT, state, degrees, distance)
	end

	frame(0)
	frame(90)
	local animated: any = rigs._slots[SLOT].animated
	local steps: any = animated.steps
	local old: any = steps.active.callback
	assert(steps.active and #steps.waiting == 1, "The first crossing did not play and queue")
	assert(rigs:freeze(SLOT), "A drawn remote should freeze")
	assert(
		not steps.active and not steps.previous and #steps.waiting == 0 and not steps.left.callback,
		"A hidden rig kept step state or an Ended callback"
	)
	frame(180)
	assert(not steps.active and steps.remainder == 0, "A thawing rig played the turn since its hide")
	frame(225)
	assert(steps.active == steps.left, "The revealed rig missed its next step")
	old()
	assert(steps.active == steps.left, "A pre-hide callback released a later step")

	state.velocity = vector.create(0, 0, 1)
	frame(270)
	assert(not steps.active and not steps.previous, "A moving rig kept idle turn state")
	state.velocity = vector.zero
	frame(0)
	frame(90)
	assert(steps.active, "Returning to idle never rearmed")
	state.lands += 1
	frame(180)
	assert(
		animated.land.IsPlaying and not steps.active and #steps.waiting == 0,
		"The landing failed to take precedence"
	)
	animated.land:Stop()
	frame(270)
	assert(not steps.active, "A landing accrued turn debt")
	frame(315)
	assert(steps.active, "The first post-landing crossing was lost")
	state.epoch += 1
	frame(135)
	assert(not steps.active and #steps.waiting == 0, "An epoch change kept pending steps")
	frame(180)
	assert(steps.active, "The new epoch lost its first crossing")
	state.platform += 1
	frame(270)
	assert(not steps.active, "Changing platforms left a step active")
	frame(0)
	assert(steps.active, "A new platform failed to seed")
	frame(90, rigs._settings.lod.full + 1)
	assert(not steps.previous and not steps.active, "Leaving full detail kept turn state")
	frame(180)
	frame(90)
	assert(steps.active, "A fully detailed rig did not rearm")
	state.posture = "Crouch"
	frame(0)
	assert(not steps.active, "Crouching left a step active")
	state.posture = "Stand"
	frame(0)
	frame(90)
	local stale: any = steps.left.callback
	rigs:release(SLOT)
	state = test.checkout(SLOT)
	frame(180)
	frame(225)
	assert(
		rigs._slots[SLOT].animated.steps == steps and steps.active == steps.left,
		"Pool reuse lost tracks or the new step"
	)
	stale()
	assert(
		steps.active == steps.left and steps.active.callback and #steps.waiting == 0,
		"An old callback released a new life"
	)
	frame(315, math.huge)
	assert(not steps.active and not steps.previous, "Leaving draw distance kept turn state")
	rigs:destroy()
	return true, nil
end
