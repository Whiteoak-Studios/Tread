--[[
    A sleeping slot loops the downed clip while falling and wakes
    on the same rig. A reused rig retains its authored setting.
    No turn pair is needed.
--]]

--!strict
local TurnRig = require("../../Trials/TurnRig")

local SLOT: number = 7

return function (): (boolean, string | nil)
	local test: any = TurnRig.new(nil)
	local rigs: any = test.rigs
	local state: any = test.checkout(SLOT)
	state.posture = "Downed"
	test.frame(SLOT, state, 0)
	local animated: any = rigs._slots[SLOT].animated
	local downed: any = animated.tracks.downed
	assert(not downed.Looped and animated.playing == downed, "A downed player lost the authored loop flag")
	downed:Stop()
	test.frame(SLOT, state, 0, nil, true)
	assert(downed.Looped and downed.IsPlaying and downed.plays == 2, "A sleeper failed to restart an ended track")
	for height: number = 10, 0, -1 do
		state.position = vector.create(0, height, 0)
		state.facing += math.rad(5)
		test.frame(SLOT, state, 0, nil, true)
		assert(
			downed.Looped and downed.plays == 2 and not animated.planted,
			"Falling restarted or displaced the sleeper pose"
		)
	end

	state.posture = "Stand"
	test.frame(SLOT, state, 0)
	assert(
		animated.playing == animated.tracks.idle and not downed.IsPlaying and not downed.Looped,
		"Waking failed to restore idle and the old loop flag"
	)
	state.posture = "Downed"
	test.frame(SLOT, state, 0, nil, true)
	rigs:release(SLOT)
	assert(animated.downLoop == nil and not downed.Looped, "Release leaked the forced loop to the pool")
	downed.Looped = true
	test.checkout(SLOT)
	test.frame(SLOT, state, 0, nil, true)
	rigs:release(SLOT)
	assert(downed.Looped and animated.downLoop == nil, "Release changed an already looping clip")
	rigs:destroy()
	return true, nil
end
