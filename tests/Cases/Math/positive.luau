--[[
    Math.positive passes a number above 0 and short of infinity, the least
    of them included, and refuses 0, -0, a negative, NaN, either infinity
    and every value that isn't a number
--]]

--!strict
local Environment = require("../../Environment")

local MATH: string = "src/Step/Math.luau"
local LEAST: number = 2 ^ -1074 -- The least number above 0

type Row = { value: unknown, want: boolean }

return function (): (boolean, string | nil)
	local Math: any = Environment.load(MATH)

	local rows: { Row } = {
		{ value = LEAST, want = true },
		{ value = 0.02, want = true },
		{ value = 1, want = true },
		{ value = 1e308, want = true },
		{ value = 0, want = false },
		{ value = -0, want = false },
		{ value = -LEAST, want = false },
		{ value = -1, want = false },
		{ value = 0 / 0, want = false },
		{ value = math.huge, want = false },
		{ value = -math.huge, want = false },
		{ value = "1", want = false },
		{ value = {}, want = false },
		{ value = nil, want = false },
	}

	for _, row: Row in rows do
		local got: boolean = Math.positive(row.value)
		if got ~= row.want then
			return false, `Math.positive({row.value}) gave {got}, where {row.want} was expected`
		end
	end

	return true, nil
end
