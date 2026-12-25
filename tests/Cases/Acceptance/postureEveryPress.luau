--[[
    Crouch and stand answer every press: a crouch level that flips on ticks
    in a row is the body's posture on each of them, and the same presses
    under a low ceiling leave a crouched body crouched
--]]

--!strict
local Environment = require("../../Environment")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local FLIPS: number = 10 -- Ticks in a row the crouch level flips on, on for the first

-- Open floor, clear of every fixture part
local OPEN_X: number = -20
local OPEN_Z: number = 15

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local fixtures: any = globals.game:GetService("ServerScriptService").Fixtures.Step
	local Casts: any = globals.require(fixtures.Collision)
	local Ceiling: any = globals.require(fixtures.Ceiling)
	local Course: any = globals.require(fixtures.Course)
	local Harness: any = globals.require(fixtures.Ticks.Harness)

	local world: any = Harness.newWorld(Casts(Ceiling.parts))

	--[[
	    The posture a body ends each tick of the flips in, crouch pressed
	    on every tick its level turns on
	--]]

	local function flip(state: any): { string }
		local order: any = Course.command()
		local postures: { string } = {}

		for tick: number = 1, FLIPS do
			order.crouch = tick % 2 == 1
			order.pressed.crouch = order.crouch
			Harness.advance(state, world, order, 1)
			table.insert(postures, state.posture)
		end

		return postures
	end

	local grounded: boolean = true
	local open: any = Course.state(vector.create(OPEN_X, Harness.resting, OPEN_Z), grounded)

	for tick: number, posture: string in flip(open) do
		local want: string = tick % 2 == 1 and "Crouch" or "Stand"
		if posture ~= want then
			return false, `On the open floor tick {tick} of the presses ended in {posture}, not {want}`
		end
	end

	local center: vector = Ceiling.ceiling.center
	local under: any = Course.state(vector.create(center.x, Harness.resting, center.z), grounded)
	under.posture = "Crouch"

	for tick: number, posture: string in flip(under) do
		if posture ~= "Crouch" then
			return false, `Under the ceiling tick {tick} of the presses ended in {posture}, not Crouch`
		end
	end

	return true, nil
end
