--[[
    Math.TURN is a turn and Math.DEGREES a degree in radians, each the bits
    of the expression every module that counts in them wrote for itself
--]]

--!strict
local Environment = require("../../Environment")

local MATH: string = "src/Step/Math.luau"

return function (): (boolean, string | nil)
	local Math: any = Environment.load(MATH)

	local turn: number = 2 * math.pi
	local degree: number = math.pi / 180

	if Math.TURN ~= turn then
		return false, `Math.TURN is {Math.TURN}, where a turn is {turn} radians`
	elseif Math.DEGREES ~= degree then
		return false, `Math.DEGREES is {Math.DEGREES}, where a degree is {degree} radians`
	end

	return true, nil
end
