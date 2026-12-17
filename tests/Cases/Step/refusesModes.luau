--[[
    The step refuses a mode or a move mode it has no tick for, a Mounted mode
    and a Flying move mode, naming the one it was handed
--]]

--!strict
local Environment = require("../../Environment")

local TICKS: string = "tests/Fixtures/Step/Ticks.luau"

return function (): (boolean, string | nil)
	return Environment.load(TICKS).run("refusesModes")
end
