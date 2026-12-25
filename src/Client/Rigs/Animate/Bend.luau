--[[
    How each leg of the template bends, read once from its joints, and the
    layer each step writes over the Animator's pose: the waist's tilt, the
    neck's turn and each planted leg bent to its target
--]]

--!strict
--!native
local Math = require(script.Parent.Parent.Parent.Parent.Step.Math)
local Types = require(script.Parent.Parent.Parent.Config.Types.Animate)

local ROOT: string = "Root" -- The joint the legs hang from, between the root part and the hips
local NEARLY: number = 1e-6 -- The shortest length, or the widest a cross of two directions, that still points a way
local FORWARD: vector = vector.create(0, 0, -1) -- The rig's facing in its root's space, the way every knee bends
local UP: vector = vector.create(0, 1, 0) -- The rig's up in its root's space, which a hinge falls back on

-- The legs whose feet plant, by their logical joints from the hip down
local LEGS: { { hip: string, knee: string, ankle: string } } = {
	{ hip = "LeftHip", knee = "LeftKnee", ankle = "LeftAnkle" },
	{ hip = "RightHip", knee = "RightKnee", ankle = "RightAnkle" },
}

type Animated = Types.Animated
type Frame = Types.Frame
type Leg = Types.Leg
type Place = Types.Place

local Bend = {}

-- A rotation's columns applied to a direction
local function turn(x: vector, y: vector, z: vector, direction: vector): vector
	return x * direction.x + y * direction.y + z * direction.z
end

-- A direction in a rotation's own axes, the rotation undone
local function unturn(x: vector, y: vector, z: vector, direction: vector): vector
	return vector.create(vector.dot(x, direction), vector.dot(y, direction), vector.dot(z, direction))
end

-- A Transform that moves nothing and turns by the rotation whose columns these are
local function rotation(x: vector, y: vector, z: vector): CFrame
	return CFrame.new(0, 0, 0, x.x, y.x, z.x, x.y, y.y, z.y, x.z, y.z, z.z)
end

-- A CFrame as a Frame: the directions its rotation turns the axes to, and its place
local function frameOf(cframe: CFrame): Frame
	local px: number, py: number, pz: number, r00: number, r01: number, r02: number, r10: number, r11: number, r12: number, r20: number, r21: number, r22: number =
		cframe:GetComponents()

	return {
		x = vector.create(r00, r10, r20),
		y = vector.create(r01, r11, r21),
		z = vector.create(r02, r12, r22),
		p = vector.create(px, py, pz),
	}
end

-- One frame in another's axes: the other undone, then this one
local function within(other: Frame, frame: Frame): Frame
	return {
		x = unturn(other.x, other.y, other.z, frame.x),
		y = unturn(other.x, other.y, other.z, frame.y),
		z = unturn(other.x, other.y, other.z, frame.z),
		p = unturn(other.x, other.y, other.z, frame.p - other.p),
	}
end

-- A bone's bend axes: the hinge made square to the bone, the way back up the bone, and the axis both make
local function axes(hinge: vector, bone: vector): Frame?
	local square: vector = hinge - bone * vector.dot(hinge, bone)
	local width: number = vector.magnitude(square)
	if width < NEARLY then
		return nil
	end

	local x: vector = square / width
	local y: vector = -bone

	return { x = x, y = y, z = vector.cross(x, y), p = vector.zero }
end

-- A joint's two attachments' offsets, its C0 in the part it hangs from and its C1 in the part it moves
local function offsets(joint: AnimationConstraint): (CFrame, CFrame)
	return (joint.Attachment0 :: Attachment).CFrame, (joint.Attachment1 :: Attachment).CFrame
end

--[[
    One leg of the template, read from its joints with no pose on them, or
    why it can't bend: joints that don't chain from the root part down, a
    bone of no length, or a leg along the facing, which gives its knee no
    way to bend
--]]

local function measure(
	root: BasePart,
	joints: { [string]: AnimationConstraint },
	hip: string,
	knee: string,
	ankle: string
): (Place?, string | nil)
	local leg: string = `{hip}, {knee} and {ankle}`

	-- 1) Each joint hangs from the part the one above it moves, the Root from the root part
	local holder: Instance? = root
	local chain: { string } = { ROOT, hip, knee, ankle }
	for _, name: string in chain do
		local joint: AnimationConstraint = joints[name]
		if (joint.Attachment0 :: Attachment).Parent ~= holder then
			return nil, `The rig template's {name} joint doesn't hang from the part above it in the leg {leg}`
		end

		holder = (joint.Attachment1 :: Attachment).Parent
	end

	-- 2) Each pivot at rest, in the root part's space
	local rootC0: CFrame, rootC1: CFrame = offsets(joints[ROOT])
	local hipC0: CFrame, hipC1: CFrame = offsets(joints[hip])
	local kneeC0: CFrame, kneeC1: CFrame = offsets(joints[knee])
	local ankleC0: CFrame, ankleC1: CFrame = offsets(joints[ankle])

	local mount: CFrame = rootC1:Inverse() * hipC0
	local hipRest: CFrame = rootC0 * mount
	local kneeRest: CFrame = hipRest * hipC1:Inverse() * kneeC0
	local ankleRest: CFrame = kneeRest * kneeC1:Inverse() * ankleC0
	local footRest: CFrame = ankleRest * ankleC1:Inverse()

	local hipFrame: Frame = frameOf(hipRest)
	local kneeFrame: Frame = frameOf(kneeRest)
	local ankleFrame: Frame = frameOf(ankleRest)

	local upperBone: vector = kneeFrame.p - hipFrame.p
	local lowerBone: vector = ankleFrame.p - kneeFrame.p
	local upper: number = vector.magnitude(upperBone)
	local lower: number = vector.magnitude(lowerBone)
	if upper < NEARLY or lower < NEARLY then
		return nil, `The rig template's leg {leg} has a bone of no length`
	end

	-- 3) The rest axes: the hinge across the leg's line and the facing, made square to each bone
	local span: vector = ankleFrame.p - hipFrame.p
	local reach: number = vector.magnitude(span)
	local thigh: Frame? = nil
	local shin: Frame? = nil

	if reach > NEARLY then
		local across: vector = vector.cross(span / reach, FORWARD)
		local width: number = vector.magnitude(across)

		if width > NEARLY then
			thigh = axes(across / width, upperBone / upper)
			shin = axes(across / width, lowerBone / lower)
		end
	end

	if thigh and shin then
		local place: Place = {
			hip = hip,
			knee = knee,
			ankle = ankle,
			foot = footRest.Position,
			rest = ankleFrame.p,
			line = span / reach,
			upper = upper,
			lower = lower,
			base = frameOf(rootC0),
			mount = frameOf(mount),
			hipInThigh = within(thigh, hipFrame),
			thighInKnee = within(kneeFrame, thigh),
			kneeInShin = within(shin, kneeFrame),
			shinInAnkle = within(ankleFrame, shin),
			ankleAxes = ankleFrame,
		}

		return place, nil
	end

	return nil, `The rig template's leg {leg} points along the rig's facing at rest, so its knee has no way to bend`
end

--[[
    How each leg of the game's rig template bends, read once from its
    joints: the chain from the root part down, the bones' lengths and the
    rest axes, which every rig built from it shares. Errors naming the
    first leg whose joints don't chain, whose bone has no length or that
    points along the rig's facing

    @ root | the template's PrimaryPart, which the Root joint hangs from
    @ joints | the template's own joint instances, by logical name
--]]

function Bend.places(root: BasePart, joints: { [string]: AnimationConstraint }): { Place }
	local places: { Place } = {}
	for _, names in LEGS do
		local place: Place?, problem: string? = measure(root, joints, names.hip, names.knee, names.ankle)
		if not place then
			error(problem, 3)
		end

		table.insert(places, place)
	end

	return places
end

-- The Animator wrote the source pose this step. Each bend turns only, so a keyed translation fades to zero
local function set(joint: AnimationConstraint, target: CFrame, weight: number)
	if weight < 1 then
		local pose: CFrame = joint.Transform
		local axis: Vector3, angle: number = pose:ToObjectSpace(target):ToAxisAngle()
		angle = if angle > math.pi then angle - Math.TURN else angle
		local rotated: CFrame = pose.Rotation
		if math.abs(angle) > NEARLY then
			rotated *= CFrame.fromAxisAngle(axis, Math.lerp(0, angle, weight))
		end
		target = rotated + pose.Position * Math.lerp(1, 0, weight)
	end
	joint.Transform = target
end

--[[
    Bends one planted leg so its ankle's pivot meets its target, from the
    hips' pose this step: the knee ahead of the line from the hip to the
    target, along the rig's facing, and the leg straight toward a target
    out of reach. Each Transform turns its joint's axes from where they
    rest to where the bend puts them: the hip by the thigh's, the knee by
    the shin's against the thigh's, and the ankle back by the shin's, so
    the foot keeps the way it rests

    @ tx | the hips' pose this step, its rotation's columns and its move
--]]

local function bend(leg: Leg, tx: vector, ty: vector, tz: vector, tp: vector, weight: number)
	local place: Place = leg.place
	local base: Frame = place.base
	local mount: Frame = place.mount

	-- 1) The hip's pivot and axes under the hips' pose
	local lx: vector = turn(base.x, base.y, base.z, tx)
	local ly: vector = turn(base.x, base.y, base.z, ty)
	local lz: vector = turn(base.x, base.y, base.z, tz)
	local lp: vector = base.p + turn(base.x, base.y, base.z, tp)

	local hx: vector = turn(lx, ly, lz, mount.x)
	local hy: vector = turn(lx, ly, lz, mount.y)
	local hz: vector = turn(lx, ly, lz, mount.z)
	local hip: vector = lp + turn(lx, ly, lz, mount.p)

	-- 2) The way to the target, and the hinge across it and the facing, which the knee turns about
	local line: vector = leg.target - hip
	local distance: number = vector.magnitude(line)
	local along: vector = place.line
	if distance > NEARLY then
		along = line / distance
	end

	local hinge: vector = vector.cross(along, FORWARD)
	local width: number = vector.magnitude(hinge)
	if width > NEARLY then
		hinge /= width
	else
		hinge = vector.normalize(vector.cross(along, UP))
	end
	local ahead: vector = vector.cross(hinge, along)

	-- 3) The bones from the law of cosines, the reach held between folded and straight
	local upper: number = place.upper
	local lower: number = place.lower
	local reach: number = math.clamp(distance, math.max(math.abs(upper - lower), NEARLY), upper + lower)
	local cosine: number = math.clamp((upper * upper + reach * reach - lower * lower) / (2 * upper * reach), -1, 1)
	local thigh: vector = along * cosine + ahead * math.sqrt(1 - cosine * cosine)
	local shin: vector = vector.normalize(along * reach - thigh * upper)

	-- The bent bones' axes, the hinge first, as the place's rest axes are built
	local thighY: vector = -thigh
	local thighZ: vector = vector.cross(hinge, thighY)
	local shinY: vector = -shin
	local shinZ: vector = vector.cross(hinge, shinY)

	-- 4) The hip, against the axes the hips' pose leaves it in
	local hipInThigh: Frame = place.hipInThigh
	local hipX: vector = turn(hinge, thighY, thighZ, hipInThigh.x)
	local hipY: vector = turn(hinge, thighY, thighZ, hipInThigh.y)
	local hipZ: vector = turn(hinge, thighY, thighZ, hipInThigh.z)
	set(leg.hip, rotation(unturn(hx, hy, hz, hipX), unturn(hx, hy, hz, hipY), unturn(hx, hy, hz, hipZ)), weight)

	-- 5) The knee, by the shin's axes in the thigh's
	local kneeInShin: Frame = place.kneeInShin
	local thighInKnee: Frame = place.thighInKnee
	local sx: vector = unturn(hinge, thighY, thighZ, hinge)
	local sy: vector = unturn(hinge, thighY, thighZ, shinY)
	local sz: vector = unturn(hinge, thighY, thighZ, shinZ)
	local kneeX: vector = turn(sx, sy, sz, kneeInShin.x)
	local kneeY: vector = turn(sx, sy, sz, kneeInShin.y)
	local kneeZ: vector = turn(sx, sy, sz, kneeInShin.z)
	set(
		leg.knee,
		rotation(
			turn(thighInKnee.x, thighInKnee.y, thighInKnee.z, kneeX),
			turn(thighInKnee.x, thighInKnee.y, thighInKnee.z, kneeY),
			turn(thighInKnee.x, thighInKnee.y, thighInKnee.z, kneeZ)
		),
		weight
	)

	-- 6) The ankle, the shin's turn undone
	local ankleAxes: Frame = place.ankleAxes
	local shinInAnkle: Frame = place.shinInAnkle
	local ankleX: vector = unturn(hinge, shinY, shinZ, ankleAxes.x)
	local ankleY: vector = unturn(hinge, shinY, shinZ, ankleAxes.y)
	local ankleZ: vector = unturn(hinge, shinY, shinZ, ankleAxes.z)
	set(
		leg.ankle,
		rotation(
			turn(shinInAnkle.x, shinInAnkle.y, shinInAnkle.z, ankleX),
			turn(shinInAnkle.x, shinInAnkle.y, shinInAnkle.z, ankleY),
			turn(shinInAnkle.x, shinInAnkle.y, shinInAnkle.z, ankleZ)
		),
		weight
	)
end

-- Advance only on evaluated frames. Reversing a fade keeps its current share
local function advance(leg: Leg, step: number): number
	local weight: number = leg.weight
	if leg.planted then
		if leg.travel < 1 then
			leg.travel = math.min(leg.travel + step, 1)
			local y: number = Math.lerp(leg.from, leg.goal, leg.travel)
			leg.target = vector.create(leg.target.x, y, leg.target.z)
		end
		weight = math.min(weight + step, 1)
	else
		weight = math.max(weight - step, 0)
	end
	leg.weight = weight
	return weight * weight * (3 - 2 * weight)
end

--[[
    Writes the layer over the pose the Animator just wrote: the waist's
    tilt and the neck's turn on top of it, and each planted leg bent to its
    target. It runs in PreSimulation at every simulation step, since the
    Animator rewrites each Transform at every step, and the frame's last
    step's write is the one drawn. A throttled Animator leaves the last
    step's Transforms, layer and all, so writing them again would stack it
--]]

function Bend.layer(animated: Animated, dt: number?)
	local planting: boolean = animated.planted and not animated.level
	local layered: boolean = animated.tilted or animated.turned or planting
	if not layered or animated.animator.EvaluationThrottled then
		return
	end

	if animated.tilted then
		local waist: AnimationConstraint = animated.waist
		waist.Transform = animated.tilt * waist.Transform
	end

	if animated.turned then
		local neck: AnimationConstraint = animated.neck
		neck.Transform = animated.turn * neck.Transform
	end

	if not planting then
		return
	end

	-- Whiteoak TODO: a planted rig reads its hips' pose and makes a CFrame for each leg joint at every step; keep
	-- the last ones while that pose and the targets hold, if G5 shows what they cost
	local px: number, py: number, pz: number, r00: number, r01: number, r02: number, r10: number, r11: number, r12: number, r20: number, r21: number, r22: number =
		animated.root.Transform:GetComponents()

	local tx: vector = vector.create(r00, r10, r20)
	local ty: vector = vector.create(r01, r11, r21)
	local tz: vector = vector.create(r02, r12, r22)
	local tp: vector = vector.create(px, py, pz)

	local fade: number? = animated.idleFeet
	local step: number = 1
	if fade and fade > 0 and dt then
		step = dt * animated.speed / fade
	end
	animated.level = true
	for _, leg: Leg in animated.legs do
		local weight: number = leg.planted and 1 or 0
		if fade then
			weight = advance(leg, step)
		end
		if leg.planted or weight > 0 then
			animated.level = false
		end
		if weight > 0 then
			bend(leg, tx, ty, tz, tp, weight)
		end
	end
end

return Bend
