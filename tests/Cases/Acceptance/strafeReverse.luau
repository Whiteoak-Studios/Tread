--[[
    A strafe reversed on the ground runs the other way at full walk speed on
    the next tick, and one reversed in the air closes the game's share of the
    gap to its target each tick and never passes it
--]]

--!strict
local Environment = require("../../Environment")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"

-- Open floor, clear of every fixture part
local START_X: number = -20
local START_Z: number = 15

local STRAFED: number = 5 -- Ticks each way on the ground
local AIRBORNE: number = 10 -- Ticks the reverse is held in the air, inside the jump's own

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local fixtures: any = globals.game:GetService("ServerScriptService").Fixtures.Step
	local tread: any = globals.game:GetService("ReplicatedStorage").Packages.Tread
	local Casts: any = globals.require(fixtures.Collision)
	local Constants: any = globals.require(tread.Constants)
	local Course: any = globals.require(fixtures.Course)
	local Geometry: any = globals.require(fixtures.Geometry)
	local Harness: any = globals.require(fixtures.Ticks.Harness)
	local Math: any = globals.require(tread.Step.Math)
	local settings: any = globals.require(fixtures.Scene).settings
	local walk: number = settings.walk
	local full: number = Math.quantizeVelocity(walk) -- The walk speed as a state holds it

	local grounded: boolean = true
	local world: any = Harness.newWorld(Casts(Geometry.parts))
	local state: any = Course.state(vector.create(START_X, Harness.resting, START_Z), grounded)
	local order: any = Course.command()

	-- 1) On the ground, right and then left
	order.right = 1
	Harness.advance(state, world, order, STRAFED)
	local before: number = state.position.x
	local strafing: string? = Course.is("the strafe's speed", state.velocity.x, full)
	if strafing then
		return false, strafing
	end

	order.right = -1
	Harness.advance(state, world, order, 1)
	local reversed: string? = Course.is("the reverse's first tick's speed", state.velocity.x, -full)
		or Course.near("its move", state.position.x - before, -walk * world.delta)
		or Course.is("its mode", state.mode, "Ground")
	if reversed then
		return false, reversed
	end

	Harness.advance(state, world, order, STRAFED - 1)

	-- 2) A jump to the right, reversed in the air
	order.right = 1
	order.jump, order.pressed.jump = true, true
	Harness.advance(state, world, order, 1)
	local jumped: string? = Course.is("the jump's mode", state.mode, "Air")
		or Course.is("the jump's speed to the right", state.velocity.x, full)
	if jumped then
		return false, jumped
	end

	order.right = -1
	order.jump = false
	for tick: number = 1, AIRBORNE do
		local speed: number = state.velocity.x
		local want: number = speed + (-walk - speed) * settings.airEase * world.delta
		Harness.advance(state, world, order, 1)

		local got: number = state.velocity.x
		if state.mode ~= "Air" then
			return false, `The jump was in {state.mode} on tick {tick} of the reverse in the air`
		elseif math.abs(got - want) > Constants.VELOCITY_QUANTUM then
			return false, `On tick {tick} in the air the reverse went from {speed} to {got}, not {want}`
		elseif got < -full then
			return false, `On tick {tick} in the air the reverse ran at {got}, past its target of {-full}`
		end
	end

	return true, nil
end
