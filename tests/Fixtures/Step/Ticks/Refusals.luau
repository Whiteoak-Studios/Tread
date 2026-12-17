--[[
    The step's trials of what it refuses before a state changes: inputs out
    of range, a rules function's return that is no speed cap, and a mode or
    a move mode it has no tick for
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Course = require(script.Parent.Parent.Course)
local Harness = require(script.Parent.Harness)
local Scene = require(script.Parent.Parent.Scene)
local State = require(ReplicatedStorage.Packages.Tread.Step.State)
local Step = require(ReplicatedStorage.Packages.Tread.Step)

local RESTING: number = Harness.resting

type Allow = State.Allow
type Collision = State.Collision
type Command = State.Command
type RuleStep = State.RuleStep
type State = State.State
type Trial = Harness.Trial
type World = State.World

-- A command that changes a fresh one before a refusal is tried on it
type Change = {
	label: string,
	set: (order: Command) -> (),
	refusal: string,
}

-- What a rules function under test gives back in place of a speed cap
type Return = {
	label: string,
	give: () -> any,
}

local is = Course.is
local newCommand = Course.command
local newWorld = Harness.newWorld

--[[
    Why a step that should refuse ran, or failed with another message, or nil
--]]

local function refuses(label: string, refusal: string, ran: boolean, message: any): string?
	if ran then
		return `the step took {label}`
	elseif not string.find(`{message}`, refusal, 1, true) then
		return `the step's refusal of {label} was something other than "{refusal}": {message}`
	end

	return nil
end

local TRIALS: { Trial } = {
	{
		-- A move axis past 1, an input that is not finite and a command with no presses are each refused before the
		-- state changes
		name = "refusesInputs",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision)
			local changes: { Change } = {
				{
					label = "a forward of 1.5",
					set = function (order: Command)
						order.forward = 1.5
					end,
					refusal = "forward must be a finite number from -1 to 1",
				},
				{
					label = "a right of -2",
					set = function (order: Command)
						order.right = -2
					end,
					refusal = "right must be a finite number from -1 to 1",
				},
				{
					label = "a forward that is not a number",
					set = function (order: Command)
						order.forward = 0 / 0
					end,
					refusal = "forward must be a finite number",
				},
				{
					label = "an infinite yaw",
					set = function (order: Command)
						order.yaw = math.huge
					end,
					refusal = "yaw must be finite",
				},
				{
					label = "an infinite pitch",
					set = function (order: Command)
						order.pitch = -math.huge
					end,
					refusal = "pitch must be finite",
				},
				{
					label = "a lean that is not a number",
					set = function (order: Command)
						order.lean = 0 / 0
					end,
					refusal = "lean must be finite",
				},
				{
					label = "an infinite head yaw",
					set = function (order: Command)
						order.headYaw = math.huge
					end,
					refusal = "head yaw must be finite",
				},
				{
					label = "a head pitch that is not a number",
					set = function (order: Command)
						order.headPitch = 0 / 0
					end,
					refusal = "head pitch must be finite",
				},
				{
					label = "no presses",
					set = function (order: Command)
						(order :: any).pressed = nil
					end,
					refusal = "needs the presses",
				},
			}

			for _, change: Change in changes do
				local state: State = Scene.state(vector.create(-20, RESTING, -12), true)
				local order: Command = newCommand()
				change.set(order)

				local ran: boolean, message: any = pcall(Step.advance, state, order, world)
				local refusal: string? = refuses(change.label, change.refusal, ran, message)
					or is(`the command number after {change.label}`, state.command, 0)
				if refusal then
					return refusal
				end
			end

			return nil
		end,
	},

	{
		-- A rules function returning anything but a speed cap of 0 or more is refused
		name = "refusesRules",
		run = function (collision: Collision): string?
			local returns: { Return } = {
				{
					label = "a string",
					give = function (): any
						return "fast"
					end,
				},
				{
					label = "nothing",
					give = function (): any
						return nil
					end,
				},
				{
					label = "a number that is not one",
					give = function (): any
						return 0 / 0
					end,
				},
				{
					label = "a negative cap",
					give = function (): any
						return -1
					end,
				},
			}

			for _, row: Return in returns do
				local world: World = newWorld(collision, function (_: RuleStep, _: Allow): number
					return row.give()
				end)

				local state: State = Scene.state(vector.create(-20, RESTING, -12), true)
				local ran: boolean, message: any = pcall(Step.advance, state, newCommand(), world)
				local label: string = `rules returning {row.label}`
				local refusal: string? = refuses(label, "must return a speed cap of 0 or more", ran, message)
				if refusal then
					return refusal
				end
			end

			return nil
		end,
	},

	{
		-- A mode or a move mode the step has no tick for is refused, naming it
		name = "refusesModes",
		run = function (collision: Collision): string?
			local world: World = newWorld(collision)

			local mounted: State = Scene.state(vector.create(-20, RESTING, -12), true)
			mounted.mode = "Mounted" :: any
			local ran: boolean, message: any = pcall(Step.advance, mounted, newCommand(), world)
			local mode: string? = refuses("the Mounted mode", "The step has no mode Mounted", ran, message)
			if mode then
				return mode
			end

			local flying: State = Scene.state(vector.create(-20, RESTING, -12), true)
			flying.moveMode = "Flying" :: any
			ran, message = pcall(Step.advance, flying, newCommand(), world)

			return refuses("the Flying move mode", "The step has no move mode Flying", ran, message)
		end,
	},
}

return TRIALS
