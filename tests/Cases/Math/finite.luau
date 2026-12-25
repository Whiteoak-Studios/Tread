--[[
    Math.finite passes every finite number, -0 and the largest among them,
    and refuses NaN, both infinities and every value that isn't a number
--]]

--!strict
local Environment = require("../../Environment")

local MATH: string = "src/Step/Math.luau"
local LARGEST: number = 1.7976931348623157e308 -- The largest finite number, one step short of infinity

type Row = { value: unknown, want: boolean }

return function (): (boolean, string | nil)
	local Math: any = Environment.load(MATH)

	local rows: { Row } = {
		{ value = 0, want = true },
		{ value = -0, want = true },
		{ value = 0.02, want = true },
		{ value = -8192, want = true },
		{ value = LARGEST, want = true },
		{ value = -LARGEST, want = true },
		{ value = 0 / 0, want = false },
		{ value = math.huge, want = false },
		{ value = -math.huge, want = false },
		{ value = "1", want = false }, -- A string, which Luau's arithmetic would take as a number
		{ value = true, want = false },
		{ value = {}, want = false },
		{ value = nil, want = false },
	}

	for _, row: Row in rows do
		local got: boolean = Math.finite(row.value)
		if got ~= row.want then
			return false, `Math.finite({row.value}) gave {got}, where {row.want} was expected`
		end
	end

	return true, nil
end
