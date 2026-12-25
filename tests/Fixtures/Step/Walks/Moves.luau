--[[
    The step's collision trials of a walk on the fixture geometry: along the
    wall, up and down the step, against the riser, the ledge and the slope,
    off a drop, and a landing on the floor and on the slope
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Packages.Tread.Constants)
local Course = require(script.Parent.Parent.Course)
local Geometry = require(script.Parent.Parent.Geometry)
local Harness = require(script.Parent.Harness)
local Scene = require(script.Parent.Parent.Scene)
local State = require(ReplicatedStorage.Packages.Tread.Step.State)

local SKIN: number = Constants.SKIN
local FLOOR: number = Geometry.floor
local RESTING: number = Harness.resting
local RADIUS: number = Scene.settings.radius
local EAST: vector = Harness.east

type Part = Geometry.Part
type State = State.State
type Trial = Harness.Trial
type World = State.World

local grounded = Harness.grounded
local near = Course.near
local slopeAt = Harness.slopeAt
local top = Course.top
local walk = Harness.walk

--[[
    The slope face's height at x
--]]

local function slopeHeight(x: number): number
	local foot: vector = Geometry.slopeFoot
	local normal: vector = Geometry.slopeNormal

	return foot.y - normal.x * (x - foot.x) / normal.y
end

local TRIALS: { Trial } = {
	{
		-- A diagonal walk into the wall stops a skin short of it and slides along it the whole way
		name = "wallSlide",
		run = function (world: World): string?
			local wall: Part = Geometry.wall
			local start: vector = vector.create(15, RESTING, -22)
			local diagonal: vector = vector.create(8, 0, 5) -- Its 0.25-stud tick along Z is whole quanta, so nothing rounds away
			local ticks: number = 12

			local state: State = Scene.state(start, true)
			walk(state, world, diagonal, ticks)

			local at: vector = state.position
			local face: number = wall.center.x - wall.size.x / 2

			return near("x", at.x, face - RADIUS - SKIN)
				or near("z", at.z, start.z + diagonal.z * ticks * world.delta)
				or near("y", at.y, RESTING)
				or grounded(state, true)
		end,
	},

	{
		-- A move that would end inside a skin of the wall without reaching it still stops a skin short, so the next
		-- quantizing never puts the hull in a wall its casts would then ignore
		name = "nearMiss",
		run = function (world: World): string?
			local wall: Part = Geometry.wall
			local face: number = wall.center.x - wall.size.x / 2
			local short: number = SKIN / 4 -- Where the move alone would leave the hull's front, short of the face
			local state: State =
				Scene.state(vector.create(face - short - RADIUS - EAST.x * world.delta, RESTING, -22), true)
			walk(state, world, EAST, 1)

			return near("x", state.position.x, face - RADIUS - SKIN) or grounded(state, true)
		end,
	},

	{
		-- A walk onto the 0.5-stud step climbs it and goes on along its top
		name = "stepClimb",
		run = function (world: World): string?
			local state: State = Scene.state(vector.create(6, RESTING, -8), true)
			walk(state, world, EAST, 12)

			local at: vector = state.position

			return near("x", at.x, 12) or near("y", at.y, top(Geometry.step) + SKIN) or grounded(state, true)
		end,
	},

	{
		-- Walking off the step's far edge, the snap follows the ground down to the floor
		name = "stepDown",
		run = function (world: World): string?
			local state: State = Scene.state(vector.create(14, top(Geometry.step) + SKIN, -8), true)
			walk(state, world, EAST, 8)

			local at: vector = state.position

			return near("x", at.x, 18) or near("y", at.y, RESTING) or grounded(state, true)
		end,
	},

	{
		-- The 1-stud riser is past the step height, so the walk stops a skin short of its side
		name = "riserBlock",
		run = function (world: World): string?
			local riser: Part = Geometry.riser
			local state: State = Scene.state(vector.create(6, RESTING, 6), true)
			walk(state, world, EAST, 12)

			local at: vector = state.position
			local face: number = riser.center.x - riser.size.x / 2

			return near("x", at.x, face - RADIUS - SKIN) or near("y", at.y, RESTING) or grounded(state, true)
		end,
	},

	{
		-- The ledge's top sits under a quarter skin below a step-up's lifted hull, ground it was pressed into rather than
		-- climbed, so the step up is refused and the walk stops a skin short of its side
		name = "ledgeSliver",
		run = function (world: World): string?
			local ledge: Part = Geometry.ledge
			local state: State = Scene.state(vector.create(6, RESTING, ledge.center.z), true)
			walk(state, world, EAST, 12)

			local at: vector = state.position
			local face: number = ledge.center.x - ledge.size.x / 2

			return near("x", at.x, face - RADIUS - SKIN) or near("y", at.y, RESTING) or grounded(state, true)
		end,
	},

	{
		-- Walking off the riser's edge, a drop past the snap's reach, leaves the ground, which keeps the height it
		-- last stood at on the riser
		name = "dropOff",
		run = function (world: World): string?
			local height: number = top(Geometry.riser) + SKIN
			local state: State = Scene.state(vector.create(14, height, 6), true)
			walk(state, world, EAST, 7)

			local at: vector = state.position

			return near("x", at.x, 17.5)
				or near("y", at.y, height)
				or grounded(state, false)
				or near("the ground's height", state.groundHeight, height)
		end,
	},

	{
		-- A falling body lands on the floor through the ground probe, its fall stopped and the floor its ground's height
		name = "land",
		run = function (world: World): string?
			local state: State = Scene.state(vector.create(-20, FLOOR + 3, 20), false)
			state.velocity = vector.create(0, -10, 0)
			walk(state, world, vector.zero, 6)

			return near("y", state.position.y, RESTING)
				or near("fall", state.velocity.y, 0)
				or grounded(state, true)
				or near("the ground's height", state.groundHeight, RESTING)
		end,
	},

	{
		-- Walking into the slope, too steep to walk, gains no height and stops a skin from its face
		name = "slopeBlock",
		run = function (world: World): string?
			local state: State = Scene.state(vector.create(4, RESTING, 20), true)
			walk(state, world, EAST, 12)

			-- The hull's front bottom edge meets the face, and a level approach covers the skin over its cosine
			local at: vector = state.position
			local stop: number = slopeAt(at.y) - RADIUS - SKIN / -Geometry.slopeNormal.x

			return near("x", at.x, stop) or near("y", at.y, RESTING) or grounded(state, true)
		end,
	},

	{
		-- Landing on the slope, steep but still stood on, grounds the body with its uphill edge a skin from the face
		name = "slopeLand",
		run = function (world: World): string?
			local state: State = Scene.state(vector.create(13, FLOOR + 8, 20), false)
			walk(state, world, vector.zero, 20)

			local at: vector = state.position
			local want: number = slopeHeight(at.x + RADIUS) + SKIN / Geometry.slopeNormal.y

			return grounded(state, true) or near("y", at.y, want)
		end,
	},
}

return TRIALS
