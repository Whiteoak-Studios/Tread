--[[
    A moving copy tips with the swim stroke while its view stays free.
    The world can opt in too. No other gait keeps the offset, even on
    a change of pose at the same position and facing
--]]

--!strict
local TurnRig = require("../../Trials/TurnRig")

local SLOT: number = 7
local OTHER: number = 8
local SPEED: number = 3.04
local FLOAT: number = 1.83
local AIM: number = math.rad(-30)
local EPSILON: number = 1e-5
local FEET: vector = vector.create(7, 5, -4)
local STROKE: vector = vector.create(0, 0, -SPEED)

local function check(entry: any, yaw: number, degrees: number)
	local up: any = entry.root.CFrame.UpVector
	local pitch: number = math.rad(degrees)
	local reach: number = math.sin(pitch)
	assert(math.abs(up.Y - math.cos(pitch)) < EPSILON, `Expected {degrees} degrees of forward pitch`)
	assert(math.abs(up.X + math.sin(yaw) * reach) < EPSILON, "The stroke turned away from its facing in X")
	assert(math.abs(up.Z + math.cos(yaw) * reach) < EPSILON, "The stroke turned away from its facing in Z")
end

return function (): (boolean, string | nil)
	local test: any = TurnRig.new(TurnRig.pair())
	local rigs: any = test.rigs
	local state: any = test.checkout(SLOT, true)
	test.checkout(OTHER)
	local world: any = rigs._slots[SLOT]
	local copy: any = rigs._copy
	local other: any = rigs._slots[OTHER]
	local first: any = test.settings.firstPerson
	state.position = FEET
	state.eyeHeight = 2.5
	state.facing = math.rad(43)

	local function frame()
		rigs:pose(SLOT, state, 1, AIM)
		test.Steps.owner(rigs, SLOT, state, state.facing)
		rigs:pose(OTHER, state, 1, AIM)
		rigs:frame()
		assert(state.position == FEET and state.eyeHeight == 2.5, "The draw moved the body or its eye")
		assert(world.animated.pitch == AIM and copy.animated.pitch == 0, "The copy followed camera pitch")
	end

	frame()
	rigs._world = { settings = { swim = SPEED, floatDepth = FLOAT, walk = 10 }, collision = rigs._collision }
	for _, entry: any in { world, copy, other } do
		entry.animated.tracks.swim.WeightCurrent = 1
	end

	state.mode = "Swim"
	state.grounded = false
	state.velocity = STROKE
	frame()
	check(world, state.facing, 0)
	check(copy, state.facing, 0)

	first.swimPitch = 90
	copy.animated.tracks.swim.WeightCurrent = 0.5
	frame()
	check(copy, state.facing, 45)
	copy.animated.tracks.swim.WeightCurrent = 1

	-- On the fixture the top of the upper torso lies 1.7 studs above the root. Its depth is 1 stud. Check its
	-- forwardmost rest corner throughout the pitch, even as the player looks down and turns
	for slice: number = 0, 10 do
		state.facing += math.rad(17)
		state.velocity = STROKE * (slice / 10)
		frame()
		local root: any = copy.root.CFrame
		local point: any = root.Position + root.UpVector * 1.7 + root.LookVector * 0.5
		local behind: number = (point.X - FEET.x) * math.sin(state.facing) + (point.Z - FEET.z) * math.cos(state.facing)
		assert(behind > 0.1, "The torso entered the camera's near plane")
		if slice == 5 then
			check(copy, state.facing, 45)
		end
	end

	check(copy, state.facing, 90)
	check(world, state.facing, 0)
	check(other, state.facing, 0)
	assert(math.abs(copy.root.CFrame.Y - FEET.y - FLOAT) < EPSILON, "The horizontal copy missed the float line")
	assert(copy.animated.playing == copy.animated.tracks.swim, "The pitch replaced the swim track")

	test.settings.swimPitch = 90
	first.swimPitch = nil
	state.velocity = vector.create(SPEED, 5, 0)
	frame()
	for _, entry: any in { world, copy, other } do
		check(entry, state.facing, 90)
	end
	local gap: any = copy.target.Position - world.target.Position
	assert(math.abs(gap.Magnitude - first.back) < EPSILON, "The copy lost its back distance")
	assert(rigs:placeOf(SLOT) == FEET, "The swimmer's reported position followed the visual offset")

	first.swimPitch = 0
	frame()
	check(copy, state.facing, 0)
	check(world, state.facing, 90)

	first.swimPitch = 90
	first.back = 0
	frame()
	check(copy, state.facing, 90)
	state.velocity = vector.create(0, 4, 0)
	frame()
	check(copy, state.facing, 0)
	assert(copy.animated.playing == copy.animated.tracks.swimIdle, "A rise alone played the moving stroke")
	state.velocity = STROKE
	frame()
	state.mode = "Ground"
	state.grounded = true
	frame()
	check(copy, state.facing, 0)
	check(world, state.facing, 0)
	assert(math.abs(copy.target.Y - FEET.y - rigs._rootHeight) < EPSILON, "The ground kept the swim offset")
	rigs:destroy()
	return true, nil
end
