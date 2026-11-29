--[[
    An end inside geometry is read as the step reads it: the exact overlap
    query over the hull of the body's own posture, touching clear, and the
    depth by which the rest height under it sits over the feet, strictly
--]]

--!strict
local Environment = require("../../Environment")
local Harness = require("../../Fixtures/DevG1/Harness")

local SKIN: number = Environment.load("src/Constants.luau").SKIN
local QUANTUM: number = 1 / 512 -- Studs a position rounds to, so a feet height on it is exact in both number types

-- One body's feet over the floor's top at 0, and what the checks must give
type Row = {
	feet: number,
	posture: string,
	x: number, -- Under the ceiling part or clear of it
	overlaps: boolean,
	depth: number?,
}

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local G1: any = loaded.G1

	-- The floor's top at 0, and a ceiling part at x 30 whose bottom is at 4, under a standing hull's top and over a
	-- crouched one's
	local floor: Harness.Part = Harness.part(vector.create(0, -1, 0), vector.create(100, 2, 100))
	local ceiling: Harness.Part = Harness.part(vector.create(30, 6, 0), vector.create(10, 4, 10))
	local walk: Harness.Walk = Harness.context(
		loaded,
		{ floor, ceiling },
		{},
		vector.zero,
		vector.zero,
		function (): number
			return 0
		end
	)
	local world: any = Harness.world(loaded, walk.context)

	local rows: { Row } = {
		{ feet = SKIN, posture = "Stand", x = 0, overlaps = false, depth = nil }, -- Resting a skin over it
		{ feet = 0, posture = "Stand", x = 0, overlaps = false, depth = nil }, -- Touching it, as the step's > reads it
		{ feet = -5 * QUANTUM, posture = "Stand", x = 0, overlaps = true, depth = 5 * QUANTUM }, -- Within the skin
		{ feet = -0.5, posture = "Stand", x = 0, overlaps = true, depth = 0.5 }, -- Past it
		{ feet = SKIN, posture = "Crouch", x = 30, overlaps = false, depth = nil },
		{ feet = SKIN, posture = "Stand", x = 30, overlaps = true, depth = nil },
	}

	for _, row: Row in rows do
		local state: any = loaded.State.new()
		state.position = vector.create(row.x, row.feet, 0)
		state.posture = row.posture

		local overlaps: boolean, depth: number? = G1.inside(world, state)
		if overlaps ~= row.overlaps or depth ~= row.depth then
			local body: string = `A {row.posture} body at x {row.x} with its feet at {row.feet}`
			return false, `{body} gave overlaps {overlaps} and depth {depth}, not {row.overlaps} and {row.depth}`
		end
	end

	return true, nil
end
