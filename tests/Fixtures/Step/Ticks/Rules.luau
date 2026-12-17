--[[
    The step's trials of the game's rules function: its speed cap, its
    refusals, a coyote jump it allows, and the rule-state block it writes,
    each from a fixed state with fixed commands and the ending it must reach
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Course = require(script.Parent.Parent.Course)
local Geometry = require(script.Parent.Parent.Geometry)
local Harness = require(script.Parent.Harness)
local Math = require(ReplicatedStorage.Packages.Tread.Step.Math)
local Scene = require(script.Parent.Parent.Scene)
local State = require(ReplicatedStorage.Packages.Tread.Step.State)

local FLOOR: number = Geometry.floor
local RESTING: number = Harness.resting
local COYOTE: number = 2 -- Air ticks the coyote rules still allow a jump in, as Frontier Zero's do

local SETTINGS = Scene.settings
local WALK: number = SETTINGS.walk

type Allow = State.Allow
type Collision = State.Collision
type Command = State.Command
type RuleStep = State.RuleStep
type State = State.State
type Trial = Harness.Trial
type World = State.World

local advance = Harness.advance
local is = Course.is
local newCommand = Course.command
local newWorld = Harness.newWorld

local TRIALS: { Trial } = {
	{
		-- The rules function's speed cap holds the walk under it
		name = "rulesCap",
		run = function (collision: Collision): string?
			local cap: number = 4
			local world: World = newWorld(collision, function (_: RuleStep, _: Allow): number
				return cap
			end)

			local state: State = Scene.state(vector.create(-20, RESTING, -12), true)
			local order: Command = newCommand()
			order.forward = 1
			advance(state, world, order, 1)

			return is("the capped velocity's z", state.velocity.z, -cap)
		end,
	},

	{
		-- The rules function's refusals hold: no jump, no sprint, no crouch, and a crouched body stays crouched
		name = "rulesRefuse",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision, function (_: RuleStep, allow: Allow): number
				allow.jump = false
				allow.sprint = false
				allow.crouch = false
				allow.stand = false

				return math.huge
			end)

			local state: State = Scene.state(vector.create(-20, RESTING, -12), true)
			local order: Command = newCommand()
			order.forward = 1
			order.sprint = true
			order.jump, order.pressed.jump = true, true
			order.crouch, order.pressed.crouch = true, true
			advance(state, world, order, 1)

			local refused: string? = is("grounded", state.grounded, true)
				or is("the jumps", state.jumps, 0)
				or is("the posture", state.posture, "Stand")
				or is("the walk's velocity z", state.velocity.z, -WALK)
				or is("sprint", state.sprint, false)
			if refused then
				return refused
			end

			local crouched: State = Scene.state(vector.create(-20, RESTING, -16), true)
			crouched.posture = "Crouch"
			advance(crouched, world, newCommand(), 1)

			return is("the crouched body's posture", crouched.posture, "Crouch")
		end,
	},

	{
		-- A rules function may allow a jump Tread's physics would not, such as coyote time just after leaving the
		-- ground, and only inside it
		name = "coyoteJump",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision, function (step: RuleStep, allow: Allow): number
				allow.jump = allow.jump or (not step.grounded and step.airTicks <= COYOTE)

				return math.huge
			end)

			local early: State = Scene.state(vector.create(-20, FLOOR + 10, -12), false)
			early.airTicks = 1
			local order: Command = newCommand()
			order.jump, order.pressed.jump = true, true
			advance(early, world, order, 1)

			local jumped: string? = is("the jumps", early.jumps, 1)
				or is(
					"the velocity's y",
					early.velocity.y,
					Math.quantizeVelocity(SETTINGS.jump - SETTINGS.gravity * world.delta)
				)
			if jumped then
				return jumped
			end

			local late: State = Scene.state(vector.create(-20, FLOOR + 10, -16), false)
			late.airTicks = COYOTE + 1
			local lateOrder: Command = newCommand()
			lateOrder.jump, lateOrder.pressed.jump = true, true
			advance(late, world, lateOrder, 1)

			if late.velocity.y >= 0 then
				return `a jump past the coyote time rose at {late.velocity.y}`
			end

			return is("the jumps past the coyote time", late.jumps, 0)
		end,
	},

	{
		-- The rules function writes its rule-state block, which the state keeps from step to step and a copy carries,
		-- and it is told when it steps an NPC
		name = "ruleBlock",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision, function (step: RuleStep, _: Allow): number
				local block: { [string]: number } = step.block
				block.count += 1
				block.npc = step.isNpc and 1 or 0

				return math.huge
			end)

			local state: State = Scene.state(vector.create(-20, RESTING, -12), true)
			state.block.count = 0
			state.block.npc = 0
			state.npc = true
			advance(state, world, newCommand(), 5)

			local copy: State = State.new()
			State.copy(state, copy)

			return is("the block's count", state.block.count, 5)
				or is("the block's NPC flag", state.block.npc, 1)
				or is("the copy's count", copy.block.count, 5)
		end,
	},
}

return TRIALS
