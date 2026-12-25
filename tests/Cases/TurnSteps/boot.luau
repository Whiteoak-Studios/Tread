--[[
    A partial table never enables a turn, even on a later draw or life.
    A fresh pool reads the completed pair and captures the two IDs and
    threshold before a game changes them again.
--]]

--!strict
local TurnRig = require("../../Trials/TurnRig")

local SLOT: number = 7

return function (): (boolean, string | nil)
	local pair: any = TurnRig.pair()
	local partial: any = { left = pair.left }
	local test: any = TurnRig.new(partial)
	local rigs: any = test.rigs
	partial.right = pair.right

	for _ = 1, 2 do
		local state: any = test.checkout(SLOT, true)
		test.frame(SLOT, state, 0)
		test.frame(SLOT, state, 90)
		assert(
			not rigs._steps and not rigs._slots[SLOT].animated.steps,
			"An incomplete boot enabled after a late mutation"
		)
		for _, track: any in test.tracks do
			assert(track.id ~= TurnRig.left and track.id ~= TurnRig.right, "A disabled boot loaded a turn clip")
		end
		rigs:release(SLOT)
	end
	rigs:destroy()

	local fresh: any = TurnRig.new(partial)
	local pool: any = fresh.rigs
	assert(
		table.isfrozen(pool._steps) and pool._steps.threshold == 8192,
		"A new boot did not freeze the default threshold"
	)
	partial.left.AnimationId = "rbxassetid://104"
	partial.angle = 90
	partial.right = nil
	fresh.settings.turnSteps = nil
	local nextState: any = fresh.checkout(SLOT, true)
	fresh.frame(SLOT, nextState, 90)
	fresh.frame(SLOT, nextState, 135)
	local steps: any = pool._slots[SLOT].animated.steps
	assert(
		steps.active == steps.left and steps.active.id == TurnRig.left,
		"The first draw used the mutated angle or ID"
	)
	assert(
		steps.right.id == TurnRig.right and not steps.left.Looped and not steps.right.Looped,
		"A turn looped or its captured ID changed"
	)
	assert(
		steps.left.Priority.Name == "Action" and steps.right.Priority.Name == "Action",
		"Both turns must have leg overlay priority"
	)
	pool:destroy()
	assert(
		steps.left.destroyed and steps.right.destroyed and steps.ended == nil,
		"The tracks or callback survived teardown"
	)
	return true, nil
end
