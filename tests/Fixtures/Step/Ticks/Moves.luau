--[[
    The step's trials on the open floor: a walk, a turned walk, a move input
    longer than 1, a jump and its landing, two falls and the air ease, each
    from a fixed state with fixed commands and the ending it must reach
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Packages.Tread.Constants)
local Course = require(script.Parent.Parent.Course)
local Geometry = require(script.Parent.Parent.Geometry)
local Harness = require(script.Parent.Harness)
local Scene = require(script.Parent.Parent.Scene)
local State = require(ReplicatedStorage.Packages.Tread.Step.State)

local FLOOR: number = Geometry.floor
local RESTING: number = Harness.resting
local WEST: number = Course.west

local SETTINGS = Scene.settings
local WALK: number = SETTINGS.walk

type Collision = State.Collision
type Command = State.Command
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
		-- A walk ahead at yaw 0 moves along -Z at the walk speed, set at once, on the ground the whole way
		name = "walkForward",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision)
			local state: State = Scene.state(vector.create(-20, RESTING, 25), true)
			local order: Command = newCommand()
			order.forward = 1
			advance(state, world, order, 10)

			local at: vector = state.position

			return near("x", at.x, -20)
				or near("z", at.z, 20)
				or near("y", at.y, RESTING)
				or is("the velocity's z", state.velocity.z, -WALK)
				or is("grounded", state.grounded, true)
				or is("the mode", state.mode, "Ground")
		end,
	},

	{
		-- Turned a quarter turn, the same walk goes along -X instead, through the step's own sine and cosine
		name = "turnedWalk",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision)
			local state: State = Scene.state(vector.create(-20, RESTING, 15), true)
			local order: Command = newCommand()
			order.forward = 1
			order.yaw = WEST
			advance(state, world, order, 10)

			local at: vector = state.position

			return near("x", at.x, -25) or near("z", at.z, 15) or near("the facing", state.facing, WEST)
		end,
	},

	{
		-- A move input longer than 1 gains nothing: its diagonal ends where one scaled to a length of 1 does
		name = "longMove",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision)
			local long: State = Scene.state(vector.create(-20, RESTING, 0), true)
			local unit: State = Scene.state(vector.create(-20, RESTING, 0), true)
			local longOrder: Command = newCommand()
			local unitOrder: Command = newCommand()
			longOrder.forward, longOrder.right = 1, 1
			unitOrder.forward, unitOrder.right = math.sqrt(0.5), math.sqrt(0.5)

			advance(long, world, longOrder, 10)
			advance(unit, world, unitOrder, 10)

			-- Each axis of the velocity rounds to its own quantum, so the speed is held to within one
			local velocity: vector = long.velocity
			local speed: number = math.sqrt(velocity.x * velocity.x + velocity.z * velocity.z)
			if math.abs(speed - WALK) > Constants.VELOCITY_QUANTUM then
				return `the long move ran at {speed}, where the walk's {WALK} was expected`
			end

			return near("the long move's x", long.position.x, unit.position.x)
				or near("the long move's z", long.position.z, unit.position.z)
		end,
	},

	{
		-- One jump press leaves the ground at the jump speed, counts one jump and one landing back on the floor,
		-- light, at a speed under a jump's own plus one tick of gravity
		name = "jumpLand",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision)
			local state: State = Scene.state(vector.create(-20, RESTING, -10), true)
			local order: Command = newCommand()
			order.jump = true
			order.pressed.jump = true

			local landing: number, apex: number = 0, 0
			for _ = 1, 30 do
				local speed: number = advance(state, world, order, 1)
				if speed > 0 then
					landing = speed
					apex = state.apex
				end
			end

			-- A jump rises its speed squared over twice gravity, sampled at most an eighth of a tick of gravity under it
			-- and a quantum off the feet's own
			local most: number = SETTINGS.jump + SETTINGS.gravity * world.delta
			local highest: number = SETTINGS.jump * SETTINGS.jump / (2 * SETTINGS.gravity)
			local rise: number = highest - SETTINGS.gravity * world.delta * world.delta / 8 - Constants.POSITION_QUANTUM
			if landing <= 0 then
				return "it never landed with a landing that counted"
			elseif landing >= most then
				return `it landed at {landing}, past the {most} a jump on level ground never reaches`
			elseif apex - RESTING < rise or apex - RESTING > highest then
				return `its apex was {apex - RESTING} above the floor, outside {rise} to {highest}`
			end

			return is("the jumps", state.jumps, 1)
				or is("the landings", state.lands, 1)
				or is("heavy", state.heavy, false)
				or is("grounded", state.grounded, true)
				or near("y", state.position.y, RESTING)
		end,
	},

	{
		-- A fall from 10 studs lands heavy, faster than any jump lands on level ground
		name = "fallHeavy",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision)
			local state: State = Scene.state(vector.create(-20, FLOOR + 10, -14), false)
			local landing: number = advance(state, world, newCommand(), 40)

			local most: number = SETTINGS.jump + SETTINGS.gravity * world.delta
			if landing <= most then
				return `it landed at {landing}, where a fall from 10 studs lands past {most}`
			end

			return is("the landings", state.lands, 1)
				or is("heavy", state.heavy, true)
				or is("the mode", state.mode, "Ground")
				or near("y", state.position.y, RESTING)
		end,
	},

	{
		-- A drop of half a stud lands inside the game's landing airtime, so it counts no landing
		name = "curbLanding",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision)
			local state: State = Scene.state(vector.create(-20, RESTING + 0.5, -14), false)
			local landing: number = advance(state, world, newCommand(), 6)

			return is("the landing speed", landing, 0)
				or is("the landings", state.lands, 0)
				or is("grounded", state.grounded, true)
				or near("y", state.position.y, RESTING)
		end,
	},

	{
		-- In the air the level velocity moves toward the move at the air ease, 3 a second, and gravity pulls it down
		name = "airEase",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision)
			local state: State = Scene.state(vector.create(-20, FLOOR + 20, -10), false)
			local order: Command = newCommand()
			order.forward = 1

			-- A fifteenth of the way from 0 toward -10, then from there, each on the 1/64 stud a second quanta
			advance(state, world, order, 1)
			local first: string? = is("the first tick's velocity z", state.velocity.z, -1.5)
				or is("the first tick's velocity y", state.velocity.y, -3.40625)
			if first then
				return first
			end

			advance(state, world, order, 1)

			return is("the second tick's velocity z", state.velocity.z, -2.78125)
				or is("grounded", state.grounded, false)
		end,
	},
}

return TRIALS
