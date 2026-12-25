--[[
    The step's collision trials of hulls that overlap or come close: a body
    sunk in the floor, the wall and the vault, the clear test, the casts,
    and another body's hull met, landed on and passed through downed
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Collide = require(ReplicatedStorage.Packages.Tread.Step.Collide)
local Constants = require(ReplicatedStorage.Packages.Tread.Constants)
local Course = require(script.Parent.Parent.Course)
local Geometry = require(script.Parent.Parent.Geometry)
local Harness = require(script.Parent.Harness)
local Scene = require(script.Parent.Parent.Scene)
local State = require(ReplicatedStorage.Packages.Tread.Step.State)

local SKIN: number = Constants.SKIN
local QUANTUM: number = Constants.POSITION_QUANTUM
local FLOOR: number = Geometry.floor
local RESTING: number = Harness.resting
local RADIUS: number = Scene.settings.radius
local STANDING: number = Scene.settings.standing
local HULL: vector = vector.create(2 * RADIUS, STANDING, 2 * RADIUS) -- The standing hull's size
local EAST: vector = Harness.east

type Collision = State.Collision
type Hit = State.Hit
type State = State.State
type Trial = Harness.Trial
type World = State.World

local grounded = Harness.grounded
local near = Course.near
local slopeAt = Harness.slopeAt
local top = Course.top
local walk = Harness.walk

--[[
    A cast's hit checked against where it should land, or why it missed
--]]

local function landed(label: string, found: Hit?, distance: number, normal: vector): string?
	if not found then
		return `{label} hit nothing`
	end

	return near(`{label}'s distance`, found.distance, distance)
		or near(`{label}'s normal x`, found.normal.x, normal.x)
		or near(`{label}'s normal y`, found.normal.y, normal.y)
		or near(`{label}'s normal z`, found.normal.z, normal.z)
end

local TRIALS: { Trial } = {
	{
		-- A body sunk into the floor rises by its sinking to rest a skin above it
		name = "sunkFloor",
		run = function (world: World): string?
			local state: State = Scene.state(vector.create(-20, FLOOR - 0.3, -8), true)
			local stuck: number? = Collide.depenetrate(state, world, false)
			if stuck then
				return `it found no clear spot, sunk {stuck}`
			end

			local at: vector = state.position

			return near("y", at.y, RESTING) or near("x", at.x, -20) or near("z", at.z, -8)
		end,
	},

	{
		-- A body inside the wall leaves it level, at the first distance and way that is clear: a hull's width along +X
		name = "wallInside",
		run = function (world: World): string?
			local start: vector = vector.create(Geometry.wall.center.x, RESTING, Geometry.wall.center.z)
			local state: State = Scene.state(start, true)
			local stuck: number? = Collide.depenetrate(state, world, true)
			if stuck then
				return `it found no clear spot, sunk {stuck}`
			end

			local at: vector = state.position

			return near("x", at.x, start.x + 2 * RADIUS) or near("y", at.y, RESTING) or near("z", at.z, start.z)
		end,
	},

	{
		-- A body inside the vault, deeper than every reach, stays where it is and is reported stuck, sunk none
		name = "vaultStuck",
		run = function (world: World): string?
			local start: vector = vector.create(Geometry.vault.center.x, FLOOR + 3, Geometry.vault.center.z)
			local state: State = Scene.state(start, true)
			local stuck: number? = Collide.depenetrate(state, world, true)
			if stuck == nil then
				return "it found a clear spot inside the vault, which no reach leaves"
			elseif stuck ~= 0 then
				return `it reported sinking {stuck}, where it sank none`
			end

			local at: vector = state.position

			return near("x", at.x, start.x) or near("y", at.y, start.y) or near("z", at.z, start.z)
		end,
	},

	{
		-- Open air is clear, the wall is not, a quantum above the floor is, and a quantum into it is not
		name = "clear",
		run = function (world: World): string?
			local half: number = STANDING / 2
			local wall: vector = Geometry.wall.center

			if not Collide.clear(vector.create(-20, FLOOR + 3, 0), HULL, world) then
				return "a hull in open air was not clear"
			elseif Collide.clear(vector.create(wall.x, FLOOR + 3, wall.z), HULL, world) then
				return "a hull inside the wall was clear"
			elseif not Collide.clear(vector.create(-20, FLOOR + QUANTUM + half, 0), HULL, world) then
				return "a hull a quantum above the floor was not clear"
			elseif Collide.clear(vector.create(-20, FLOOR - QUANTUM + half, 0), HULL, world) then
				return "a hull a quantum into the floor was clear"
			end

			return nil
		end,
	},

	{
		-- The casts themselves: a ray, a box sweep, the rest height and a sphere sweep, each against a known face
		name = "casts",
		run = function (world: World): string?
			local collision: Collision = world.collision
			local half: number = STANDING / 2
			local up: vector = vector.create(0, 1, 0)
			local stepTop: number = top(Geometry.step)
			local wallFace: number = Geometry.wall.center.x - Geometry.wall.size.x / 2
			local eyeRadius: number = RADIUS - SKIN -- The eye's sphere, the hull's half width less the skin

			local rayDown: string? = landed(
				"the ray down",
				collision.ray(vector.create(-20, FLOOR + 10, 0), vector.create(0, -20, 0)),
				10,
				up
			)
			if rayDown then
				return rayDown
			end

			if collision.ray(vector.create(-20, FLOOR + 10, 0), vector.create(0, 5, 0)) then
				return "the ray up into open air hit something"
			end

			local onStep: Hit? = collision.sweep(vector.create(13, FLOOR + 4, -8), HULL, vector.create(0, -10, 0))
			local stepSweep: string? = landed("the sweep onto the step", onStep, FLOOR + 4 - half - stepTop, up)
			if stepSweep then
				return stepSweep
			end

			local toSlope: Hit? = collision.sweep(vector.create(4, RESTING + half, 20), HULL, EAST)
			local slopeSweep: string? =
				landed("the sweep into the slope", toSlope, slopeAt(RESTING) - RADIUS - 4, Geometry.slopeNormal)
			if slopeSweep then
				return slopeSweep
			end

			local rest: number? = collision.rest(vector.create(9, FLOOR + 3, -8), HULL)
			if not rest then
				return "the rest height over the step's edge found nothing"
			end

			local restAt: string? = near("the rest height over the step's edge", rest, stepTop)
			if restAt then
				return restAt
			end

			local toWall: Hit? = collision.sphere(vector.create(15, FLOOR + 4, -22), eyeRadius, EAST)

			return landed("the sphere into the wall", toWall, wallFace - 15 - eyeRadius, vector.create(-1, 0, 0))
		end,
	},

	{
		-- Another body's hull stops a walk a skin short of it
		name = "hullStop",
		run = function (world: World): string?
			local other: State = Scene.state(vector.create(-20, RESTING, 0), true)
			local state: State = Scene.state(vector.create(-26, RESTING, 0), true)
			world.bodies = { other, state }
			walk(state, world, EAST, 10)

			local at: vector = state.position

			return near("x", at.x, other.position.x - 2 * RADIUS - SKIN) or near("y", at.y, RESTING)
		end,
	},

	{
		-- A body falling onto another's head lands on its hull top and stands on it
		name = "headLand",
		run = function (world: World): string?
			local other: State = Scene.state(vector.create(-20, RESTING, 0), true)
			local state: State = Scene.state(vector.create(-20, RESTING + STANDING + 1, 0), false)
			world.bodies = { other, state }

			local standingOn: State? = walk(state, world, vector.zero, 10)
			if standingOn ~= other then
				return "it ended standing on no body's hull, where the other's was expected"
			end

			return near("y", state.position.y, RESTING + STANDING + SKIN) or grounded(state, true)
		end,
	},

	{
		-- A downed body blocks no one, so a walk passes through its hull
		name = "downedPass",
		run = function (world: World): string?
			local other: State = Scene.state(vector.create(-20, RESTING, 0), true)
			other.posture = "Downed"
			local state: State = Scene.state(vector.create(-26, RESTING, 0), true)
			world.bodies = { other, state }
			walk(state, world, EAST, 16)

			return near("x", state.position.x, -18) or near("y", state.position.y, RESTING)
		end,
	},
}

return TRIALS
