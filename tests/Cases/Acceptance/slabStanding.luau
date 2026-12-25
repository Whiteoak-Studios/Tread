--[[
    Standing and walking under a slab a quarter stud over the standing hull,
    the body stays standing and its eye keeps the game's clearance below the
    slab, under the height it stands at in the open
--]]

--!strict
local Environment = require("../../Environment")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"

-- Open floor, clear of every fixture part
local START_X: number = -20
local START_Z: number = 15

local SLAB_SIZE: vector = vector.create(12, 1, 12) -- Centered on the start
local ROOM: number = 0.25 -- Studs from the standing hull's height to the slab's underside
local STOOD: number = 20 -- Ticks stood still under it
local WALKED: number = 10 -- And walked, ending with the eye still under it

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local fixtures: any = globals.game:GetService("ServerScriptService").Fixtures.Step
	local Casts: any = globals.require(fixtures.Collision)
	local Course: any = globals.require(fixtures.Course)
	local Eye: any = globals.require(globals.game:GetService("ReplicatedStorage").Packages.Tread.Step.Eye)
	local Geometry: any = globals.require(fixtures.Geometry)
	local Harness: any = globals.require(fixtures.Ticks.Harness)
	local settings: any = globals.require(fixtures.Scene).settings

	local underside: number = Geometry.floor + settings.standing + ROOM
	local held: number = underside - settings.clearance

	local parts: { any } = table.clone(Geometry.parts)
	table.insert(parts, {
		name = "Slab",
		center = vector.create(START_X, underside + SLAB_SIZE.y / 2, START_Z),
		size = SLAB_SIZE,
		tilt = 0,
	})

	local grounded: boolean = true
	local world: any = Harness.newWorld(Casts(parts))
	local state: any = Course.state(vector.create(START_X, Harness.resting, START_Z), grounded)
	local order: any = Course.command()

	-- With no slab the eye would stand over where the slab holds it, or the case proves nothing
	local open: number = state.position.y + state.eyeHeight
	if open <= held + Course.tolerance then
		return false, `The standing eye is at y {open} in the open, no higher than the {held} the slab holds it to`
	end

	--[[
	    Steps the body for a stretch, and gives why it left standing or its
	    eye ended anywhere but the clearance under the slab, or nil
	--]]

	local function under(stretch: string, ticks: number): string?
		for tick: number = 1, ticks do
			Harness.advance(state, world, order, 1)
			if state.posture ~= "Stand" then
				return `{stretch} under the slab it was in {state.posture} on tick {tick}`
			end
		end

		return Course.near(`the eye {stretch} under the slab`, Eye.clear(state, world).y, held)
	end

	local failure: string? = under("standing", STOOD)
	if failure then
		return false, failure
	end

	order.forward = 1
	failure = under("walking", WALKED)
		or Course.near("the walk under the slab", START_Z - state.position.z, settings.walk * world.delta * WALKED)
	if failure then
		return false, failure
	end

	return true, nil
end
