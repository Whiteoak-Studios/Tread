--[[
    A teleport's set-down: every field of a body's step state a landing
    sets, the exact depenetration, the dropped queue and the moved range query
--]]

--!strict
local Collide = require(script.Parent.Parent.Parent.Step.Collide)
local Commands = require(script.Parent.Parent.Commands)
local Connections = require(script.Parent.Parent.Connections)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Mantle = require(script.Parent.Parent.Parent.Step.Mantle)
local Range = require(script.Parent.Parent.Range)
local Slide = require(script.Parent.Parent.Parent.Step.Slide)
local State = require(script.Parent.Parent.Parent.Step.State)
local Types = require(script.Parent.Parent.Parent.Types)

local EPOCHS: number = Constants.EPOCHS

type Character = Types.Character
type Connection = Connections.Connection
type StepState = State.State
type World = State.World

local SetDown = {}

--[[
    Sets a body down at a destination, in this order: the position and the
    facing, no velocity, a slide's cooldown started, the mantle ended in
    the air off the ground with both timers at 0, off any ladder or
    platform, the apex and the last ground at the destination, one more
    epoch, the exact depenetration, the queued commands dropped and the
    range query moved. Gives back how far a body no spot frees sank, or nil
--]]

function SetDown.place(
	character: Character,
	state: StepState,
	connection: Connection,
	position: vector,
	facing: number,
	world: World
): number?
	state.position = position
	state.facing = facing
	state.velocity = vector.zero

	-- A teleport ends a slide as every end but leaving the ground does, so it starts the cooldown
	if state.mode == "Slide" then
		Slide.finish(state, world)
	end

	Mantle.cancel(state)
	state.grounded = false
	state.airTicks = 0
	state.groundTicks = 0
	state.ladder = 0
	state.platform = 0
	state.apex = position.y
	state.groundHeight = position.y
	state.epoch = (state.epoch + 1) % EPOCHS

	local exact: boolean = true -- A landing runs the exact overlap query, not only the rest height
	local stuck: number? = Collide.depenetrate(state, world, exact)
	Commands.drop(connection)
	Range.set(character._slot, state.position, character.player.Name)

	return stuck
end

return SetDown
