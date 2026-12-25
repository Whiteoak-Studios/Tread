--[[
    The hit shapes on the step's vector: a posture's shapes crossed from the
    shared table, placed at the feet, facing, lean and aim pitch, and the
    posture a body is hit through, which the history and the client share
--]]

--!strict
--!native
local Engine = require(script.Parent.Engine)
local Math = require(script.Parent.Math)
local State = require(script.Parent.State)
local Types = require(script.Parent.Parent.Types)

local DEGREES: number = Math.DEGREES -- Radians a degree of lean

type Mode = State.Mode
type Posture = State.Posture

-- One capsule of a hit shape, on the step's vector: in the character's own space, or placed in the world
export type Shape = {
	from: vector,
	to: vector,
	radius: number,
}

-- One posture's hit shapes crossed onto vector, and the height the lean and aim pitch tilt every point above about
export type Shapes = {
	body: Shape,
	zones: { [string]: Shape },
	waist: number,
	bend: number, -- The most radians of aim pitch either way from level that tilt them, math.huge for no limit
}

-- One posture's shapes placed, which Shapes.place rewrites in place
export type Placed = {
	body: Shape,
	zones: { [string]: Shape },
}

-- One posture's hit shapes as the shared table's hitShapes give them
type GameShapes = {
	body: Types.Shape,
	zones: { [string]: Types.Shape },
	waist: number,
}

local Shapes = {}

-- One capsule from the shared table crossed onto vector, as a new table
local function crossShape(shape: Types.Shape): Shape
	return { from = Engine.toVector(shape.from), to = Engine.toVector(shape.to), radius = shape.radius }
end

--[[
    A posture's hit shapes from the shared table crossed onto vector, every
    capsule a new table, so the result can also be placed into, and the
    waist rounded to the float32 the points it is compared with hold, so a
    point set on the waist never sits above it

    @ bend | the shared table's hitShapes.bend, degrees, nil for no limit
--]]

function Shapes.cross(shapes: GameShapes, bend: number?): Shapes
	local zones: { [string]: Shape } = {}

	for name: string, shape: Types.Shape in shapes.zones do
		zones[name] = crossShape(shape)
	end

	return {
		body = crossShape(shapes.body),
		zones = zones,
		waist = vector.create(0, shapes.waist, 0).y,
		bend = bend and math.rad(bend) or math.huge,
	}
end

--[[
    A point of a shape in the character's own space, placed: tilted about
    the waist when it sits above it, by the lean first, a positive lean to
    the right, then by the pitch about the body's right, a positive pitch
    tipping it back, as the rig's CFrame.Angles(pitch, 0, -lean) turns its
    Waist; then turned by the yaw and moved to the feet. Own space has +X
    right and +Z back, as the step reads it
--]]

local function point(
	at: vector,
	feet: vector,
	sine: number,
	cosine: number,
	waist: number,
	leanSine: number,
	leanCosine: number,
	pitchSine: number,
	pitchCosine: number
): vector
	local x: number, y: number, z: number = at.x, at.y, at.z

	-- Every right side reads the point as it was, and a pitch of 0 leaves the lean's own sums as they were
	if y > waist then
		local up: number = y - waist
		x, y, z =
			x * leanCosine + up * leanSine,
			waist - x * (leanSine * pitchCosine) + up * (leanCosine * pitchCosine) - z * pitchSine,
			z * pitchCosine + up * (leanCosine * pitchSine) - x * (leanSine * pitchSine)
	end

	return vector.create(feet.x + cosine * x + sine * z, feet.y + y, feet.z - sine * x + cosine * z)
end

-- Places one capsule's two points into another capsule's table, and copies its radius
local function capsule(
	from: Shape,
	into: Shape,
	feet: vector,
	sine: number,
	cosine: number,
	waist: number,
	leanSine: number,
	leanCosine: number,
	pitchSine: number,
	pitchCosine: number
)
	into.from = point(from.from, feet, sine, cosine, waist, leanSine, leanCosine, pitchSine, pitchCosine)
	into.to = point(from.to, feet, sine, cosine, waist, leanSine, leanCosine, pitchSine, pitchCosine)
	into.radius = from.radius
end

--[[
    Places a posture's shapes into a set holding the same capsules: the
    body capsule and every zone, each point above the waist tilted by the
    lean and then the aim pitch, then turned by the yaw and moved to the
    feet, with the step's own sine and cosine

    @ yaw | radians, along -Z at 0 and -X at a quarter turn
    @ lean | degrees, to the right when positive
    @ pitch | radians, up when positive, which tips the upper body back; any
    past from's bend either way is dropped
--]]

function Shapes.place(from: Shapes, into: Placed, feet: vector, yaw: number, lean: number, pitch: number)
	local sine: number = Math.sin(yaw)
	local cosine: number = Math.cos(yaw)
	local leanSine: number = Math.sin(lean * DEGREES)
	local leanCosine: number = Math.cos(lean * DEGREES)
	local bent: number = math.clamp(pitch, -from.bend, from.bend)
	local pitchSine: number = Math.sin(bent)
	local pitchCosine: number = Math.cos(bent)
	local waist: number = from.waist

	capsule(from.body, into.body, feet, sine, cosine, waist, leanSine, leanCosine, pitchSine, pitchCosine)

	for name: string, shape: Shape in from.zones do
		capsule(shape, into.zones[name], feet, sine, cosine, waist, leanSine, leanCosine, pitchSine, pitchCosine)
	end
end

--[[
    The posture a body is hit through: Downed for a lying one, Crouch while
    it swims, downed or not, and otherwise its own
--]]

function Shapes.posture(posture: Posture, mode: Mode, lying: boolean): Posture
	if lying then
		return "Downed"
	elseif mode == "Swim" then
		return "Crouch"
	end

	return posture
end

return Shapes
