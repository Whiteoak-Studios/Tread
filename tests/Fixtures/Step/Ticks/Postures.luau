--[[
    The step's trials of the body's posture and its eye: a crouch and a
    stand, a ceiling over a crouch, the lean, the head's cone, and the eye
    Eye.clear holds in open air, against the wall and under the ceiling
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ceiling = require(script.Parent.Parent.Ceiling)
local Constants = require(ReplicatedStorage.Packages.Tread.Constants)
local Course = require(script.Parent.Parent.Course)
local Eye = require(ReplicatedStorage.Packages.Tread.Step.Eye)
local Geometry = require(script.Parent.Parent.Geometry)
local Harness = require(script.Parent.Harness)
local Math = require(ReplicatedStorage.Packages.Tread.Step.Math)
local Scene = require(script.Parent.Parent.Scene)
local State = require(ReplicatedStorage.Packages.Tread.Step.State)

local SKIN: number = Constants.SKIN
local TOLERANCE: number = Course.tolerance
local RESTING: number = Harness.resting
local WEST: number = Course.west

local SETTINGS = Scene.settings
local RADIUS: number = SETTINGS.radius
local STANDING_EYE: number = Math.quantizeEye(SETTINGS.eyeStanding) -- The eye a standing body eases to, on its quanta
local CROUCHED_EYE: number = Math.quantizeEye(SETTINGS.eyeCrouched)

-- A full lean tilts the standing eye about the standing waist: across by the lean's sine, down by its cosine less 1
local STANDING_UP: number = STANDING_EYE - Scene.hitShapes.Stand.waist
local STANDING_ACROSS: number = STANDING_UP * math.sin(math.rad(SETTINGS.lean))
local STANDING_DROP: number = STANDING_UP * (math.cos(math.rad(SETTINGS.lean)) - 1)

type Collision = State.Collision
type Command = State.Command
type Part = Geometry.Part
type State = State.State
type Trial = Harness.Trial
type World = State.World

local advance = Harness.advance
local is = Course.is
local near = Course.near
local newCommand = Course.command
local newWorld = Harness.newWorld

--[[
    A lean on the i8 steps a state's lean ends each step on
--]]

local function leanSteps(value: number): number
	return math.round(value / SETTINGS.lean * Constants.LEAN_STEPS) * SETTINGS.lean / Constants.LEAN_STEPS
end

local TRIALS: { Trial } = {
	{
		-- Crouching keeps the feet where they are while the eye eases down to the crouched height, and letting go
		-- of crouch stands back up and eases it back
		name = "crouchStand",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision)
			local state: State = Scene.state(vector.create(-20, RESTING, -12), true)
			state.eyeHeight = STANDING_EYE
			local order: Command = newCommand()
			order.crouch = true
			order.pressed.crouch = true

			advance(state, world, order, 1)
			local down: string? = is("the posture", state.posture, "Crouch")
				or is("the first tick's eye", state.eyeHeight, 3.34375)
				or near("y", state.position.y, RESTING)
			if down then
				return down
			end

			advance(state, world, order, 11)
			local crouched: string? = is("the crouched eye", state.eyeHeight, CROUCHED_EYE)
			if crouched then
				return crouched
			end

			order.crouch = false
			advance(state, world, order, 1)
			local up: string? = is("the posture", state.posture, "Stand")
			if up then
				return up
			end

			advance(state, world, order, 11)

			return is("the standing eye", state.eyeHeight, STANDING_EYE)
		end,
	},

	{
		-- Under the ceiling a crouched body cannot stand, and walking out it stands once its standing hull clears
		name = "ceilingStand",
		run = function (collision: Collision): string?
			local ceiling: Part = Ceiling.ceiling
			local world: World = newWorld(collision)
			local state: State = Scene.state(vector.create(ceiling.center.x, RESTING, ceiling.center.z), true)
			state.posture = "Crouch"
			state.eyeHeight = CROUCHED_EYE
			local order: Command = newCommand()

			advance(state, world, order, 1)
			if state.posture ~= "Crouch" then
				return "it stood up under the ceiling"
			end

			order.forward = 1
			order.yaw = WEST

			local stoodAt: number? = nil
			for _ = 1, 30 do
				local before: number = state.position.x
				advance(state, world, order, 1)

				if not stoodAt and state.posture == "Stand" then
					stoodAt = before
				end
			end

			local edge: number = ceiling.center.x - ceiling.size.x / 2 - RADIUS
			if not stoodAt then
				return "it never stood up once clear of the ceiling"
			elseif stoodAt > edge + TOLERANCE then
				return `it stood up at x {stoodAt}, under the ceiling, whose edge its hull clears at {edge}`
			end

			return nil
		end,
	},

	{
		-- A lean past the game's 20° limit stops at it, 10° a tick at the 200° a second lean rate, either way
		name = "lean",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision)
			local state: State = Scene.state(vector.create(-20, RESTING, -12), true)
			local order: Command = newCommand()
			order.lean = 30

			advance(state, world, order, 1)
			local first: string? = is("the first tick's lean", state.lean, leanSteps(10))
			if first then
				return first
			end

			advance(state, world, order, 1)
			local full: string? = is("the full lean", state.lean, SETTINGS.lean)
			if full then
				return full
			end

			order.lean = -30
			advance(state, world, order, 5)

			return is("the full lean the other way", state.lean, -SETTINGS.lean)
		end,
	},

	{
		-- A head offset past the game's 75° cone is clamped to it in the command, and lean is zeroed while it is set
		name = "headCone",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision)
			local state: State = Scene.state(vector.create(-20, RESTING, -12), true)
			state.lean = SETTINGS.lean
			local order: Command = newCommand()
			order.lean = SETTINGS.lean
			order.headYaw = 100
			order.headPitch = -90

			advance(state, world, order, 1)
			local clamped: string? = is("the head yaw", order.headYaw, SETTINGS.headCone)
				or is("the head pitch", order.headPitch, -SETTINGS.headCone)
				or is("the lean while the head offset is set", state.lean, 0)
			if clamped then
				return clamped
			end

			order.headYaw = 0
			order.headPitch = 0
			advance(state, world, order, 1)

			return is("the lean once the head offset is cleared", state.lean, leanSteps(10))
		end,
	},

	{
		-- In open air the cleared eye is the wanted eye: half a lean left, facing -X, shifts it half a full lean's
		-- tilt about the standing waist sideways along +Z and half its drop down
		name = "eyeOpen",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision)
			local feet: vector = vector.create(-20, RESTING, -12)
			local state: State = Scene.state(feet, true)
			state.eyeHeight = STANDING_EYE
			state.facing = WEST
			state.lean = -SETTINGS.lean / 2

			local eye: vector = Eye.clear(state, world)

			return near("the eye's x", eye.x, feet.x)
				or near("the eye's y", eye.y, feet.y + STANDING_EYE + STANDING_DROP / 2)
				or near("the eye's z", eye.z, feet.z + STANDING_ACROSS / 2)
		end,
	},

	{
		-- Against the wall, leaning into it, the eye holds the clearance from the wall's face behind the head's center
		name = "eyeWall",
		run = function (collision: Collision): string?
			local wall: Part = Geometry.wall
			local face: number = wall.center.x - wall.size.x / 2
			local world: World = newWorld(collision)
			local feet: vector = vector.create(face - RADIUS - SKIN, RESTING, wall.center.z)
			local state: State = Scene.state(feet, true)
			state.eyeHeight = STANDING_EYE
			state.lean = SETTINGS.lean

			local eye: vector = Eye.clear(state, world)

			return near("the eye's x", eye.x, face - SETTINGS.clearance)
				or near("the eye's y", eye.y, feet.y + STANDING_EYE + STANDING_DROP)
				or near("the eye's z", eye.z, feet.z)
		end,
	},

	{
		-- Crouched under the ceiling, the eye holds the clearance below its underside
		name = "eyeCeiling",
		run = function (collision: Collision): string?
			local ceiling: Part = Ceiling.ceiling
			local world: World = newWorld(collision)
			local feet: vector = vector.create(ceiling.center.x, RESTING, ceiling.center.z)
			local state: State = Scene.state(feet, true)
			state.posture = "Crouch"
			state.eyeHeight = CROUCHED_EYE

			local eye: vector = Eye.clear(state, world)

			return near("the eye's y", eye.y, Ceiling.underside - SETTINGS.clearance)
				or near("the eye's x", eye.x, feet.x)
				or near("the eye's z", eye.z, feet.z)
		end,
	},
}

return TRIALS
