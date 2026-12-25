--[[
    Shapes crossed with a bend limit are placed at the limit for any pitch
    past it, up or down, leaning and turned, and exactly where shapes with
    no limit are for a pitch inside it
--]]

--!strict
local Environment = require("../../Environment")

local SHAPES: string = "src/Step/Shapes.luau"
local EXAMPLE: string = "tests/Fixtures/Config/Example.luau"
local FEET: vector = vector.create(10, 5, -20)
local YAW: number = 0.9 -- Radians
local LEAN: number = 15 -- Degrees, to the right
local BEND: number = 40 -- Degrees

-- A pitch the limited shapes are placed at, and the one the unlimited shapes must match it at, degrees
type Held = { pitch: number, at: number }

local HELD: { Held } = {
	{ pitch = 80, at = BEND },
	{ pitch = -80, at = -BEND },
	{ pitch = 41, at = BEND },
	{ pitch = 25, at = 25 },
	{ pitch = -25, at = -25 },
	{ pitch = 0, at = 0 },
}

-- Why one placed set differs at all from another, or nil when every point is the same
local function differs(got: any, want: any): string?
	if got.body.from ~= want.body.from or got.body.to ~= want.body.to then
		return `the body sat from {got.body.from} to {got.body.to}, not {want.body.from} to {want.body.to}`
	end

	for name: string, shape: any in want.zones do
		local other: any = got.zones[name]
		if other.from ~= shape.from or other.to ~= shape.to then
			return `the {name} sat from {other.from} to {other.to}, not {shape.from} to {shape.to}`
		end
	end

	return nil
end

return function (): (boolean, string | nil)
	local Shapes: any = Environment.load(SHAPES)
	local Example: any = Environment.load(EXAMPLE)
	local given: any = Example.shared().hitShapes.Stand

	local limited: any = Shapes.cross(given, BEND)
	local whole: any = Shapes.cross(given)
	local got: any = Shapes.cross(given)
	local want: any = Shapes.cross(given)

	for _, held: Held in HELD do
		Shapes.place(limited, got, FEET, YAW, LEAN, math.rad(held.pitch))
		Shapes.place(whole, want, FEET, YAW, LEAN, math.rad(held.at))

		local problem: string? = differs(got, want)
		if problem then
			return false, `Aimed {held.pitch}° under a {BEND}° limit, {problem}`
		end

		-- With no limit the whole pitch tilts them, so a pitch past it must sit elsewhere
		Shapes.place(whole, want, FEET, YAW, LEAN, math.rad(held.pitch))
		if held.pitch ~= held.at and differs(got, want) == nil then
			return false, `Aimed {held.pitch}°, the shapes sat the same with and without a {BEND}° limit`
		end
	end

	return true, nil
end
