--[[
    A client frame at a fraction of a tick uses the base look only.
    Teleport and prediction replay cancel both copies immediately.
    A later life does not inherit motion from the old one.
--]]

--!strict
local Handle = require("../../Fixtures/Client/Handle")
local TurnRig = require("../../Trials/TurnRig")

local SLOT: number = 7
local GENERATION: number = 1
local TICK: number = 100
local DT: number = 1 / 240

return function (): (boolean, string | nil)
	local rig: any = Handle.new({ start = false })
	local pair: any = TurnRig.pair()
	local test: any = TurnRig.new(pair)
	local rigs: any = test.rigs
	local degrees: number = 0
	local head: number = 0

	rig.pool.module.new = function (): any
		return rigs
	end
	rig.client.turnSteps = pair
	rig.client.look = function (): (number, number, number, number)
		return math.rad(degrees), 0, head, 0
	end
	rig.start()
	rig.handshake()
	rig.own(SLOT, GENERATION)
	local state: any = rig.body(vector.zero, 0, TICK)
	state.mode = "Ground"
	state.grounded = true
	rig.owner(state)
	rig.frames(1, DT)
	local animated: any = rigs._slots[SLOT].animated
	local steps: any = animated.steps
	head = 60
	rig.frames(1, DT)
	assert(not steps.active and steps.remainder == 0, "Free look moved the feet")
	degrees = 90
	rig.frames(1, DT)
	assert(steps.active == steps.left and #steps.waiting == 1, "A frame-only base turn missed a crossing")
	assert(
		rigs._copy.animated.steps.active and rig.Predict.state().facing == 0,
		"The copy failed to mirror or authority moved"
	)
	rig.send("Teleported", 8192)
	assert(
		not steps.active and not steps.previous and not rigs._copy.animated.steps.active,
		"Teleport failed to cancel both copies"
	)
	degrees = 180
	rig.frames(1, DT)
	assert(not steps.active, "The teleport destination generated a step")
	degrees = 270
	rig.frames(1, DT)
	assert(steps.active, "Turning after teleport did not rearm")
	state.position = vector.create(5, 0, 0)
	state.tick += 1
	rig.owner(state)
	assert(not steps.active and #steps.waiting == 0 and not steps.previous, "A prediction replay kept steps")
	rig.slots({ { slot = SLOT, generation = GENERATION } })
	assert(rigs._slots[SLOT] == nil and rigs._copy == nil, "The old life retained an owner rig")
	rigs:destroy()
	return true, nil
end
