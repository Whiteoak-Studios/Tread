--[[
    A body that lands on another's head jumps from it on the next tick, one
    jump counted, and rises as far as a jump off the floor
--]]

--!strict
local Environment = require("../../Environment")

local BODIES: string = "tests/Fixtures/Acceptance/Bodies.luau"

return function (): (boolean, string | nil)
	local stacked: number = 1
	local failure: string? = Environment.load(BODIES).jumpOff(stacked)
	if failure then
		return false, failure
	end

	return true, nil
end
