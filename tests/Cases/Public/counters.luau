--[[
    The public state carries the step's sprint and its 2-bit jump and land
    counters: Public.new starts them off and at 0, and each fill copies the
    step state's, a counter's wrap from 3 to 0 included
--]]

--!strict
local Environment = require("../../Environment")

local PUBLIC: string = "src/Step/Public.luau"
local SCENE: string = "tests/Fixtures/Step/Scene.luau"

local FEET: vector = vector.create(0, 1100, 0)

-- The step states filled in turn: sprinting with both counters part way, then each wrapped or moved on by one
type Row = { sprint: boolean, jumps: number, lands: number }

local ROWS: { Row } = {
	{ sprint = true, jumps = 3, lands = 2 },
	{ sprint = false, jumps = 0, lands = 3 },
	{ sprint = true, jumps = 1, lands = 0 },
}

return function (): (boolean, string | nil)
	local Public: any = Environment.load(PUBLIC)
	local Scene: any = Environment.load(SCENE)

	local world: any = Scene.world({})
	local into: any = Public.new()
	if into.sprint ~= false or into.jumps ~= 0 or into.lands ~= 0 then
		return false, `A new public state held sprint {into.sprint}, {into.jumps} jumps and {into.lands} lands`
	end

	for _, row: Row in ROWS do
		local state: any = Scene.state(FEET, true)
		state.sprint = row.sprint
		state.jumps = row.jumps
		state.lands = row.lands

		Public.fill(into, state, world, FEET, vector.create(0, 0, -1))

		if into.sprint ~= row.sprint or into.jumps ~= row.jumps or into.lands ~= row.lands then
			local got: string = `sprint {into.sprint}, {into.jumps} jumps and {into.lands} lands`
			local wanted: string = `sprint {row.sprint}, {row.jumps} jumps and {row.lands} lands`

			return false, `The fill gave {got}, not the step state's {wanted}`
		end
	end

	return true, nil
end
