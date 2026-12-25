--[[
    Both roots stay planted until a grant, then follow the world clip's
    eased yaw. The copy stays behind the base look even during a reversal
--]]

--!strict
local TurnRig = require("../../Trials/TurnRig")

local SLOT: number = 7
local OTHER: number = 8
local CAP: number = 1
local PITCH: number = math.rad(15)
local TOLERANCE: number = 1e-5

return function (): (boolean, string | nil)
	local test: any = TurnRig.new(TurnRig.pair(), CAP)
	local rigs: any = test.rigs
	local state: any = test.checkout(SLOT, true)
	local world: any = rigs._slots[SLOT]
	local copy: any = rigs._copy
	local other: any = test.checkout(OTHER)
	local rival: any = rigs._slots[OTHER]
	local position: vector = vector.create(3, 5, -7)
	state.position = position
	state.lean = 3

	local function frame(degrees: number, expected: number)
		local yaw: number = math.rad(degrees)
		state.facing = yaw
		rigs:pose(SLOT, state, 2, PITCH)
		test.Steps.owner(rigs, SLOT, state, yaw)
		rigs:frame()
		TurnRig.check(world, expected, degrees)
		TurnRig.check(copy, expected, degrees)
		assert(state.facing == yaw and state.position == position, "The render changed simulation state")
		assert(world.animated.pitch == PITCH and copy.animated.pitch == 0, "Turning changed aim pitch")
		assert(world.animated.lean == 3 and copy.animated.lean == 3, "Turning lost the lean")

		local back: number = test.settings.firstPerson.back
		local offset: any = copy.root.CFrame.Position - world.root.CFrame.Position
		assert(math.abs(offset.X - back * math.sin(yaw)) < TOLERANCE, "The copy left the base look in X")
		assert(math.abs(offset.Z - back * math.cos(yaw)) < TOLERANCE, "The copy left the base look in Z")
		assert(offset.Y == 0, "The copy and world nudged on different frames")
	end

	test.pose(OTHER, other, 0)
	frame(337.5, -22.5)
	local steps: any = world.animated.steps
	local mirror: any = copy.animated.steps
	frame(16, -22.5)
	frame(22, -22.5)
	assert(not steps.active and world.animated.planted, "A partial turn moved a foot")

	-- The nearer rig takes the first grant
	test.pose(OTHER, other, -45)
	frame(22.5, -22.5)
	assert(rival.animated.steps.active and not steps.active and #steps.waiting == 1, "The cap lost priority")
	frame(22.5, -22.5)
	assert(steps.active == steps.left and mirror.active == mirror.left, "The pair missed the next grant")

	steps.left.Length = 0.4
	steps.left.TimePosition = 0.1
	mirror.left.TimePosition = 0.2
	frame(22.5, -15.46875)
	rigs:setSpeed(0)
	frame(22.5, -15.46875)
	rigs:setSpeed(2)
	steps.left.TimePosition = 0.2
	frame(22.5, 0)
	steps.left.TimePosition = 0.3
	frame(22.5, 15.46875)
	steps.left.TimePosition = 0
	steps.left.IsPlaying = false
	frame(22.5, 15.46875)
	steps.left.finish()
	frame(22.5, 22.5)
	assert(world.animated.planted and copy.animated.planted, "Feet never returned after Ended")

	frame(-157.5, 22.5)
	assert(steps.active == steps.right and #steps.waiting == 3, "A half turn went the wrong way")
	steps.right.TimePosition = 0.5
	frame(-157.5, 0)
	local stale: any = steps.right.callback
	state.velocity = vector.create(0, 0, 1)
	frame(70, 70)
	stale()
	frame(80, 80)
	assert(not steps.active and #steps.waiting == 0 and not mirror.active, "Movement left a turn behind")
	rigs:destroy()
	return true, nil
end
