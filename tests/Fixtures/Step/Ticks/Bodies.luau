--[[
    The step's trials of a body held, passed through or pushed out: noclip
    through the wall, parked in the air, two bodies meeting, one sliding off
    another's head, and one inside the wall freed on its tenth command
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Packages.Tread.Constants)
local Course = require(script.Parent.Parent.Course)
local Geometry = require(script.Parent.Parent.Geometry)
local Harness = require(script.Parent.Harness)
local Math = require(ReplicatedStorage.Packages.Tread.Step.Math)
local Scene = require(script.Parent.Parent.Scene)
local State = require(ReplicatedStorage.Packages.Tread.Step.State)
local Step = require(ReplicatedStorage.Packages.Tread.Step)
local World = require(ReplicatedStorage.Packages.Tread.Step.World)

local SKIN: number = Constants.SKIN
local TOLERANCE: number = Course.tolerance
local FLOOR: number = Geometry.floor
local RESTING: number = Harness.resting
local WEST: number = Course.west
local EAST: number = Course.east

local SETTINGS = Scene.settings
local RADIUS: number = SETTINGS.radius
local STANDING: number = SETTINGS.standing
local WALK: number = SETTINGS.walk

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

local TRIALS: { Trial } = {
	{
		-- Noclip flies straight through the wall with no gravity and no ground
		name = "noclipWall",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision)
			local start: vector = vector.create(15, RESTING + 2, Geometry.wall.center.z)
			local state: State = Scene.state(start, false)
			state.moveMode = "Noclip"
			local order: Command = newCommand()
			order.forward = 1
			order.yaw = EAST
			advance(state, world, order, 20)

			return near("x", state.position.x, start.x + 20 * WALK * world.delta)
				or near("y", state.position.y, start.y)
				or is("grounded", state.grounded, false)
		end,
	},

	{
		-- Parked holds a body still in the air whatever its command says
		name = "parked",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision)
			local start: vector = vector.create(-20, FLOOR + 10, -12)
			local state: State = Scene.state(start, false)
			state.moveMode = "Parked"
			state.velocity = vector.create(3, -5, 0)
			local order: Command = newCommand()
			order.forward = 1
			order.jump, order.pressed.jump = true, true
			advance(state, world, order, 5)

			local velocity: vector = state.velocity

			return near("x", state.position.x, start.x)
				or near("y", state.position.y, start.y)
				or near("z", state.position.z, start.z)
				or is("the speed", velocity.x * velocity.x + velocity.y * velocity.y + velocity.z * velocity.z, 0)
		end,
	},

	{
		-- Two bodies walking at each other, stepped in slot order, stop a skin apart and never overlap
		name = "bodiesBlock",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision)
			local first: State = Scene.state(vector.create(-26, RESTING, 4), true)
			local second: State = Scene.state(vector.create(-14, RESTING, 4), true)
			World.setBodies(world, { first, second })

			local eastward: Command = newCommand()
			eastward.forward = 1
			eastward.yaw = EAST
			local westward: Command = newCommand()
			westward.forward = 1
			westward.yaw = WEST

			for _ = 1, 12 do
				advance(first, world, eastward, 1)
				advance(second, world, westward, 1)
			end

			local apart: number = second.position.x - first.position.x

			return near("their centers' distance", apart, 2 * RADIUS + SKIN)
				or near("the first's z", first.position.z, 4)
				or near("the second's z", second.position.z, 4)
		end,
	},

	{
		-- A body on another's head slides off it outward at the game's head slide, then drops beside it to the floor
		name = "headSlide",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision)
			local other: State = Scene.state(vector.create(-20, RESTING, 12), true)
			local head: number = RESTING + STANDING + SKIN
			local state: State = Scene.state(vector.create(-19.5, head, 12), true)
			World.setBodies(world, { other, state })

			local order: Command = newCommand()
			advance(state, world, order, 1)

			local slid: string? = near("the first tick's x", state.position.x, -19.5 + SETTINGS.headSlide * world.delta)
				or near("the first tick's y", state.position.y, head)
				or is("grounded on the head", state.grounded, true)
			if slid then
				return slid
			end

			advance(state, world, order, 40)

			if state.position.x - other.position.x < 2 * RADIUS - TOLERANCE then
				return `it ended at x {state.position.x}, still over the other's hull`
			end

			return near("y", state.position.y, RESTING) or is("grounded", state.grounded, true)
		end,
	},

	{
		-- A still body inside the wall, which only the exact overlap finds, stays in it on command 9 and leaves it on
		-- command 10, and a body no spot frees is handed back stuck, sunk none. Its feet start on the quantum, since
		-- a step whose rounding moves the body settles it out of the wall at once
		name = "tenthCommand",
		run = function (collision: Collision): string?
			local wall: Part = Geometry.wall
			local world: World = newWorld(collision)
			local start: vector = vector.create(wall.center.x, Math.quantize(RESTING), wall.center.z)
			local state: State = Scene.state(start, true)
			local order: Command = newCommand()

			order.number = 9
			local _: number, ninth: number? = Step.advance(state, order, world)
			local inside: string? = near("the ninth command's x", state.position.x, start.x)
				or is("the ninth command's stuck", ninth, nil)
			if inside then
				return inside
			end

			order.number = 10
			local _: number, tenth: number? = Step.advance(state, order, world)
			local freed: string? = near("the tenth command's x", state.position.x, start.x + 2 * RADIUS)
				or is("the tenth command's stuck", tenth, nil)
			if freed then
				return freed
			end

			local vault: Part = Geometry.vault
			local buried: State = Scene.state(vector.create(vault.center.x, FLOOR + 3, vault.center.z), true)
			local vaultOrder: Command = newCommand()
			vaultOrder.number = 20
			local _: number, stuck: number? = Step.advance(buried, vaultOrder, world)

			return is("the vault's stuck", stuck, 0)
		end,
	},
}

return TRIALS
