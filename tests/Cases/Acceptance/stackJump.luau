--[[
    A body that lands on the head of a body itself standing on another's
    jumps from it on the next tick, as high as from the floor
--]]

--!strict
local Environment = require("../../Environment")

local BODIES: string = "tests/Fixtures/Acceptance/Bodies.luau"

return function (): (boolean, string | nil)
	local stacked: number = 2
	local failure: string? = Environment.load(BODIES).jumpOff(stacked)
	if failure then
		return false, failure
	end

	return true, nil
end
