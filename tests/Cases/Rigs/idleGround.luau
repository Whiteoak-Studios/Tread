--[[
    An idle leg eases onto a stair, between two risers and back to the
    clip. Slopes still plant even when the feet share a contour. A missed
    ray, a turn or a new plant cannot inherit a stale bend
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Environment = require("../../Environment")

local CFrame: any = roblox.CFrame
local ANIMATE: string = "src/Client/Rigs/Animate.luau"
local COLLISION: string = "tests/Fixtures/Step/Collision.luau"
local LEGS: string = "tests/Fixtures/Rigs/Legs.luau"

local FADE: number = 0.10
local HALF: number = FADE / 2
local RISE: number = 1 -- Studs the high stair stands above the floor
local LOWER: number = 0.5
local ANGLE: number = 20 -- Degrees uphill to the right
local EPSILON: number = 1e-4
local SHIFT: number = 0.125 -- The clip offsets each hip sideways before the bend
local MARK: any = CFrame.new(SHIFT, 0, 0) * CFrame.Angles(0, 0.15, 0)
local FLOOR: { [string]: any } = {
	name = "Floor",
	center = vector.create(0, -0.5, 0),
	size = vector.create(20, 1, 20),
	tilt = 0,
}

-- A stair under the left foot only
local function stair(rise: number): { [string]: any }
	return {
		name = "Step",
		center = vector.create(-0.75, rise / 2, 0),
		size = vector.create(1.5, rise, 2),
		tilt = 0,
	}
end

return function (): (boolean, string | nil)
	local Animate = Environment.load(ANIMATE)
	local Collision = Environment.load(COLLISION)
	local Legs = Environment.load(LEGS)
	local rig: any, joints: any = Legs.rig()
	local root: any = rig.PrimaryPart
	local reach: number = root.CFrame.Position.Y
	local animated: any = Legs.animated(rig, joints)
	animated.idleFeet = FADE
	animated.speed = 1
	local left: any = animated.legs[1]
	local right: any = animated.legs[2]
	local rest: number = Legs.posed(rig, joints, left.place).ankle.Y
	local flat: any = Collision({ FLOOR })
	local high: any = Collision({ FLOOR, stair(RISE) })
	local low: any = Collision({ FLOOR, stair(LOWER) })

	local function sample(casts: any)
		Animate.plant(animated, root.CFrame, 0, reach, casts, true, true)
	end

	-- Both legs have authored keys. The level foot keeps its key even when the other foot plants
	local function layer(dt: number): number
		joints.LeftHip.Transform = MARK
		joints.LeftKnee.Transform = CFrame.identity
		joints.LeftAnkle.Transform = CFrame.identity
		joints.RightHip.Transform = MARK
		local keyed: any = joints.RightHip.Transform
		Animate.layer(animated, dt)
		assert(joints.RightHip.Transform == keyed, "The flat foot lost its idle pose")
		return Legs.posed(rig, joints, left.place).ankle.Y - rest
	end

	sample(flat)
	assert(math.abs(layer(FADE)) < EPSILON, "A flat foot moved")
	sample(high)
	local halfway: number = layer(HALF)
	assert(halfway > EPSILON and halfway < RISE - EPSILON, "The stair snapped in")
	assert(math.abs(joints.LeftHip.Transform.X - SHIFT / 2) < EPSILON, "The keyed translation snapped off")
	local held: any = joints.LeftKnee.Transform
	animated.animator.EvaluationThrottled = true
	Animate.layer(animated, FADE)
	assert(joints.LeftKnee.Transform == held and left.weight == 0.5, "A throttled step changed the pose")
	animated.animator.EvaluationThrottled = false
	animated.speed = 0
	assert(math.abs(layer(FADE) - halfway) < EPSILON, "A paused replay advanced the leg")
	animated.speed = 1
	assert(math.abs(layer(HALF) - RISE) < EPSILON, "The ankle missed the top of the step")
	assert(math.abs(joints.LeftHip.Transform.X) < EPSILON, "The full bend left the hip translated")
	sample(low)
	assert(math.abs(layer(HALF) - (RISE + LOWER) / 2) < EPSILON, "The ankle snapped between stairs")
	assert(math.abs(layer(HALF) - LOWER) < EPSILON, "The ankle missed the lower step")
	sample(flat)
	local releasing: number = layer(HALF)
	assert(releasing > EPSILON and releasing < LOWER - EPSILON, "The bend snapped off")
	sample(low)
	assert(math.abs(layer(HALF) - LOWER) < EPSILON, "Reversing the fade restarted it")
	sample(flat)
	layer(FADE)
	assert(animated.level and joints.LeftHip.Transform == joints.RightHip.Transform, "The idle pose never returned")

	-- Both feet are in reach with lowered hips. The slope's top face passes through the origin
	local angle: number = math.rad(ANGLE)
	local ramp: any = Collision({
		{
			name = "Ramp",
			center = vector.create(math.sin(angle), -math.cos(angle), 0) / 2,
			size = vector.create(20, 1, 20),
			tilt = ANGLE,
		},
	})
	animated.idleFeet = 0
	joints.Root.Transform = CFrame.new(0, -LOWER, 0)
	for _, yaw: number in { 0, math.pi / 2 } do
		root.CFrame = CFrame.new(0, reach, 0) * CFrame.Angles(0, yaw, 0)
		sample(ramp)
		Animate.layer(animated, 0)
		assert(left.planted and right.planted, "A slope was mistaken for level ground")
		for _, leg: any in animated.legs do
			local foot: any = root.CFrame:PointToWorldSpace(leg.place.foot)
			local expected: number = rest + foot.X * math.tan(angle)
			local y: number = Legs.posed(rig, joints, leg.place).ankle.Y
			assert(math.abs(y - expected) < EPSILON, "The ankle missed the slope")
		end
	end

	sample(Collision({}))
	assert(animated.level and not left.planted and not right.planted, "A missing ray kept an old target")
	animated.idleFeet = FADE
	root.CFrame = CFrame.new(0, reach, 0)
	sample(high)
	layer(FADE)
	Animate.plant(animated, root.CFrame, 0, reach, flat, false, false)
	layer(HALF)
	assert(joints.LeftHip.Transform == joints.RightHip.Transform, "A disabled plant overrode a turn")
	Animate.plant(animated, root.CFrame, 0, reach, flat, true, false)
	layer(HALF)
	assert(animated.level and left.weight == 0, "A new plant inherited the old bend")
	return true, nil
end
