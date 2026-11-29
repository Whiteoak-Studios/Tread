--[[
    A moving target's side points are pushed out along their own sides by
    how far it moves over the look-ahead, and only the leading point is
    moved, by its velocity over the look-ahead
--]]

--!strict
local Environment = require("../../Environment")

local HARNESS: string = "tests/Fixtures/AntiEsp/Harness.luau"
local TOLERANCE: number = 1e-6 -- Studs a ray's end may sit from where it should
local VELOCITY: vector = vector.create(6, 0, 8) -- 10 studs/s, mostly along the line toward the viewer

-- The standing target's six ends with its feet at (0, 0, -40) on a line along -Z, the viewer's right +X: its side
-- points pushed out by its 10 studs/s over the harness's 0.2 s look-ahead, 2 studs, and its torso led by its velocity
-- over it
local ENDS: { vector } = {
	vector.create(0, 5, -40),
	vector.create(-3.4, 4, -40),
	vector.create(3.4, 4, -40),
	vector.create(1.2, 3, -38.4),
	vector.create(-2.5, 1, -40),
	vector.create(2.5, 1, -40),
}

return function (): (boolean, string | nil)
	local Harness: any = Environment.load(HARNESS)
	local harness: any = Harness.new()
	harness.wall = Harness.solid

	local _, viewer: any = harness:player("Viewer", vector.zero)
	local target: number = harness:body("Player", vector.create(0, 0, -40))
	harness.states[target].velocity = VELOCITY

	Harness.AntiEsp.isHidden(viewer, target)
	harness:slice(0)

	if #harness.rays ~= #ENDS then
		return false, `The test cast {#harness.rays} rays, not {#ENDS}`
	end

	for index: number, finish: vector in ENDS do
		local ended: vector = harness.rays[index].to
		if vector.magnitude(ended - finish) > TOLERANCE then
			return false, `Point {index} ended at {ended}, not {finish}`
		end
	end

	return true, nil
end
