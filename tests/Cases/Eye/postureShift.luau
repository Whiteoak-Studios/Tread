--[[
    A full lean moves the cleared eye where it tilts the hit shapes' point at
    the eye's height about the posture's own waist, standing and crouched, a
    swimmer through the crouched waist, and toward the lean either way
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Environment = require("../../Environment")

local EYE: string = "src/Step/Eye.luau"
local SHAPES: string = "src/Step/Shapes.luau"
local WORLD: string = "src/Step/World.luau"
local CASTS: string = "tests/Fixtures/Step/Collision.luau"
local SCENE: string = "tests/Fixtures/Step/Scene.luau"
local RATE: number = 20
local LEAN: number = 30 -- Frontier Zero's full lean, degrees
local FEET: vector = vector.create(10, 1100, -20)
local YAW: number = 0.7 -- A facing that is no quarter turn, radians
local LEVEL: number = 0 -- The aim pitch, which the eye's shift never reads
local NEAR: number = 0.001

-- Frontier Zero's full-lean shifts in the body's own space, across and down, from its eyes and waists
local STANDING: vector = vector.create(0.885, -0.237, 0)
local CROUCHED: vector = vector.create(0.5, -0.134, 0)

-- One body to clear: its posture, its mode, its eye height and the shift a full lean to the right gives it
type Pose = { name: string, posture: string, mode: string, eye: number, waist: number, shift: vector }

-- Rules that cap no speed
local function rules(_: any, _: any): number
	return math.huge
end

return function (): (boolean, string | nil)
	local Eye: any = Environment.load(EYE)
	local Shapes: any = Environment.load(SHAPES)
	local World: any = Environment.load(WORLD)
	local Scene: any = Environment.load(SCENE)

	local settings: any = table.clone(Scene.settings)
	settings.lean = LEAN

	local hitShapes: any = Scene.hitShapes
	local world: any = World.new(settings, RATE, Environment.load(CASTS)({}), nil, rules, true, hitShapes)
	local stand: number = hitShapes.Stand.waist
	local crouch: number = hitShapes.Crouch.waist

	local poses: { Pose } = {
		{ name = "standing", posture = "Stand", mode = "Ground", eye = 4.17, waist = stand, shift = STANDING },
		{ name = "crouched", posture = "Crouch", mode = "Ground", eye = 2.5, waist = crouch, shift = CROUCHED },
		{ name = "swimming", posture = "Stand", mode = "Swim", eye = 2.5, waist = crouch, shift = CROUCHED },
	}

	for _, pose: Pose in poses do
		local state: any = Scene.state(FEET, true)
		state.posture = pose.posture
		state.mode = pose.mode
		state.eyeHeight = pose.eye

		-- 1) Facing -Z, the shift lies in own space: across to the right and down
		state.lean = LEAN
		local eye: vector = Eye.clear(state, world) - FEET - vector.create(0, pose.eye, 0)
		if vector.magnitude(eye - pose.shift) > NEAR then
			return false, `A full lean shifted the {pose.name} eye by {eye}, where {pose.shift} was expected`
		end

		-- 2) Turned, and either way, the eye is the hit shapes' point at its height placed at that lean
		local point: any = roblox.Vector3.new(0, pose.eye, 0)
		local given: any = { body = { from = point, to = point, radius = 0 }, zones = {}, waist = pose.waist }
		local placed: any = Shapes.cross(given)
		state.facing = YAW

		for _, lean: number in { LEAN, -LEAN } do
			state.lean = lean
			Shapes.place(Shapes.cross(given), placed, FEET, YAW, lean, LEVEL)

			local cleared: vector = Eye.clear(state, world)
			if vector.magnitude(cleared - placed.body.from) > NEAR then
				return false,
					`At {lean}°, the {pose.name} eye sat at {cleared}, not the tilted point {placed.body.from}`
			end
		end
	end

	return true, nil
end
