--[[
    The rules function's speed cap holds a walk under it: a tick walking
    forward under a cap of 4 ends moving at the cap
--]]

--!strict
local Environment = require("../../Environment")

local TICKS: string = "tests/Fixtures/Step/Ticks.luau"

return function (): (boolean, string | nil)
	return Environment.load(TICKS).run("rulesCap")
end
