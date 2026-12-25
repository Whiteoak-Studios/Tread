--[[
    Bodies stacked on one spot of the open floor, and one dropped over the
    top head that jumps on the tick after it lands, held against the same
    drop and jump over the bare floor
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Fixtures = script.Parent.Parent.Step

local Casts = require(Fixtures.Collision)
local Constants = require(ReplicatedStorage.Packages.Tread.Constants)
local Course = require(Fixtures.Course)
local Geometry = require(Fixtures.Geometry)
local Harness = require(Fixtures.Ticks.Harness)
local Scene = require(Fixtures.Scene)
local State = require(ReplicatedStorage.Packages.Tread.Step.State)
local World = require(ReplicatedStorage.Packages.Tread.Step.World)

local SKIN: number = Constants.SKIN
local STANDING: number = Scene.settings.standing
local SPOT_X: number = -20 -- Open floor, clear of every fixture part
local SPOT_Z: number = 12
local DROP: number = 1 -- Studs over the surface the body starts at, in the air
local LANDING_TICKS: number = 40 -- The most the drop may take
local RISE_TICKS: number = 5 -- Ticks from the jump's press the two rises are held together on
local RISE_TOLERANCE: number = 2 * Constants.POSITION_QUANTUM -- Each rise's two ends are rounded to the quantum

type Command = State.Command
type State = State.State
type World = State.World

local Bodies = {}

--[[
    Drops a body over a surface with the other bodies given, steps it with
    no input until it lands, then presses jump on the next tick. Fills rises
    with how far it has risen on each tick from the press, and gives back
    why it landed or jumped wrong, or nil
--]]

local function jump(label: string, others: { State }, surface: number, rises: { number }): string?
	local world: World = Harness.newWorld(Casts(Geometry.parts))
	local state: State = Scene.state(vector.create(SPOT_X, surface + DROP, SPOT_Z), false)
	local bodies: { State } = table.clone(others)
	table.insert(bodies, state)
	World.setBodies(world, bodies)

	local order: Command = Course.command()
	local ticks: number = 0
	while not state.grounded and ticks < LANDING_TICKS do
		Harness.advance(state, world, order, 1)
		ticks += 1
	end

	local fell: string? = Course.is(`{label}'s grounded after {ticks} ticks`, state.grounded, true)
		or Course.near(`{label}'s landing`, state.position.y, surface + SKIN)
	if fell then
		return fell
	end

	local from: number = state.position.y
	order.jump, order.pressed.jump = true, true

	for tick: number = 1, RISE_TICKS do
		Harness.advance(state, world, order, 1)
		table.insert(rises, state.position.y - from)

		local refused: string? = Course.is(`{label}'s jump count {tick} ticks from the press`, state.jumps, 1)
			or Course.is(`{label}'s mode {tick} ticks from the press`, state.mode, "Air")
		if refused then
			return refused
		end
	end

	return nil
end

--[[
    Stands a stack of bodies, each a skin over the head of the one under it,
    and gives back why one dropped on the top head did not land there and
    jump off it as high as from the floor, or nil

    @ stacked | how many bodies stand under the one that jumps, 1 or more
--]]

function Bodies.jumpOff(stacked: number): string?
	local stack: { State } = {}
	local surface: number = Geometry.floor

	for _ = 1, stacked do
		table.insert(stack, Scene.state(vector.create(SPOT_X, surface + SKIN, SPOT_Z), true))
		surface += SKIN + STANDING
	end

	local rises: { number }, control: { number } = {}, {}
	local failure: string? = jump("The body on a head", stack, surface, rises)
		or jump("The body on the floor", {}, Geometry.floor, control)
	if failure then
		return failure
	end

	for tick: number, rise: number in rises do
		if math.abs(rise - control[tick]) > RISE_TOLERANCE then
			return `{tick} ticks from the press the jump off a head had risen {rise}, and one off the floor {control[tick]}`
		end
	end

	return nil
end

return Bodies
