--[[
    Steering and rising together while holding jump stay within the
    speed cap the rules return
--]]

--!strict
local Environment = require("../../Environment")

local SWIMS: string = "tests/Fixtures/Step/Swims.luau"

return function (): (boolean, string | nil)
	return Environment.load(SWIMS).run("riseCap")
end
