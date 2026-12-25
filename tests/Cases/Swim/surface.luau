--[[
    Holding jump raises a swimmer faster than floating, even when moving
    with a downward look, and letting go lets it dive again
--]]

--!strict
local Environment = require("../../Environment")

local SWIMS: string = "tests/Fixtures/Step/Swims.luau"

return function (): (boolean, string | nil)
	return Environment.load(SWIMS).run("surface")
end
