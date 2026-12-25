--[[
    Math.MILLISECONDS is the milliseconds in a second, the bits of the
    expression every module that counts in them wrote for itself
--]]

--!strict
local Environment = require("../../Environment")

local MATH: string = "src/Step/Math.luau"

return function (): (boolean, string | nil)
	local Math: any = Environment.load(MATH)

	local second: number = 1000

	if Math.MILLISECONDS ~= second then
		return false, `Math.MILLISECONDS is {Math.MILLISECONDS}, where a second is {second} milliseconds`
	end

	return true, nil
end
