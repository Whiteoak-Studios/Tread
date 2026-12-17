--[[
    Math.whole passes a whole number of 0 or more, -0 among them, and
    refuses a fraction, a negative, NaN, both infinities and a non-number
--]]

--!strict
local Environment = require("../../Environment")

local MATH: string = "src/Step/Math.luau"

type Row = { value: unknown, want: boolean }

return function (): (boolean, string | nil)
	local Math: any = Environment.load(MATH)

	local rows: { Row } = {
		{ value = 0, want = true },
		{ value = -0, want = true },
		{ value = 1, want = true },
		{ value = 65535, want = true },
		{ value = 2 ^ 53, want = true },
		{ value = 0.5, want = false },
		{ value = 7.25, want = false },
		{ value = -1, want = false },
		{ value = -2.5, want = false },
		{ value = 0 / 0, want = false },
		{ value = math.huge, want = false },
		{ value = -math.huge, want = false },
		{ value = "3", want = false },
		{ value = {}, want = false },
		{ value = nil, want = false },
	}

	for _, row: Row in rows do
		local got: boolean = Math.whole(row.value)
		if got ~= row.want then
			return false, `Math.whole({row.value}) gave {got}, where {row.want} was expected`
		end
	end

	return true, nil
end
