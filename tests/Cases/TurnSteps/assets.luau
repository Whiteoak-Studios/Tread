--[[
    A missing right clip cannot leave a playable left behind. No
    crossing builds while a copy still has a track of zero length,
    and the next valid observation seeds in place.
--]]

--!strict
local TurnRig = require("../../Trials/TurnRig")

local SLOT: number = 7

return function (): (boolean, string | nil)
	local test: any = TurnRig.new(TurnRig.pair())
	local rigs: any = test.rigs
	local state: any = test.checkout(SLOT)
	test.fail = TurnRig.right
	test.frame(SLOT, state, 0)
	local failed: any = rigs._slots[SLOT].animated
	assert(
		failed.checkedSteps and not failed.steps and failed.playing == failed.tracks.idle,
		"A refused pair displaced idle"
	)
	local last: any = test.tracks[#test.tracks]
	assert(last.id == TurnRig.left and last.destroyed, "The unpaired track survived a load error")
	test.fail = nil
	state.facing = math.rad(90)
	test.frame(SLOT, state, 90)
	TurnRig.check(rigs._slots[SLOT], 90, 90)
	assert(not failed.steps and test.tracks[#test.tracks] == last, "A failed pair was retried")
	rigs:destroy()

	local owner: any = TurnRig.new(TurnRig.pair())
	local own: any = owner.checkout(SLOT, true)
	owner.frame(SLOT, own, 0)
	local steps: any = owner.rigs._slots[SLOT].animated.steps
	local other: any = owner.rigs._copy.animated.steps
	other.right.Length = 0
	own.facing = math.rad(90)
	owner.frame(SLOT, own, 90)
	TurnRig.check(owner.rigs._slots[SLOT], 90, 90)
	TurnRig.check(owner.rigs._copy, 90, 90)
	own.facing = math.pi
	owner.frame(SLOT, own, 180)
	TurnRig.check(owner.rigs._slots[SLOT], 180, 180)
	assert(not steps.active and not other.active and not steps.previous, "Debt built while only one copy was ready")
	other.right.Length = 1
	owner.frame(SLOT, own, 270)
	TurnRig.check(owner.rigs._slots[SLOT], 270, 270)
	assert(not steps.active and #steps.waiting == 0, "Readiness should seed without playing")
	owner.frame(SLOT, own, 225)
	assert(steps.active == steps.right and other.active == other.right, "The two copies did not resume together")
	owner.rigs:destroy()
	return true, nil
end
