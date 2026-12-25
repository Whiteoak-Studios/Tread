--[[
    A jump adds nothing to a mantle's reach: halfway up one, a top past reach
    of the ground last stood on is refused though in reach of the feet, while
    a top in reach starts the mantle in the air
--]]

--!strict
local Environment = require("../../Environment")

local MANTLES: string = "tests/Fixtures/Step/Mantles.luau"

return function (): (boolean, string | nil)
	return Environment.load(MANTLES).run("jumpFirst")
end
