--[[
    The shared table's hash changes with hitShapes.bend, given or left out
    and from one limit to another, so a client under another limit than its
    server's never connects
--]]

--!strict
local Environment = require("../../Environment")

local CONFIG: string = "src/Config.luau"
local EXAMPLE: string = "tests/Fixtures/Config/Example.luau"
local BEND: number = 40 -- Degrees
local OTHER: number = 41

return function (): (boolean, string | nil)
	local Config = Environment.load(CONFIG)
	local Example = Environment.load(EXAMPLE)

	-- The example's hash under a limit, or with none
	local function under(bend: number?): number
		local shared = Example.shared()
		shared.hitShapes.bend = bend

		return Config.hash(shared)
	end

	if under(BEND) ~= under(BEND) then
		return false, `Two tables with a bend of {BEND} hashed apart`
	elseif under(BEND) == under(nil) then
		return false, `The hash ignored a bend of {BEND} given where the other table gives none`
	elseif under(BEND) == under(OTHER) then
		return false, `The hash ignored a bend of {OTHER} in place of {BEND}`
	end

	return true, nil
end
