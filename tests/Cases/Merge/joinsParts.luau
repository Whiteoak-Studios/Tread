--[[
    Merge puts every function of every part onto the module's table under
    its own name, and leaves each member the table already held as it was
--]]

--!strict
local Environment = require("../../Environment")

local MERGE: string = "src/Functions/Merge.luau"
local MODULE: string = "Mod" -- The module the merge would name in a refusal

local function start() end
local function count() end
local function double() end
local function label() end
local function base() end

return function (): (boolean, string | nil)
	local Merge: any = Environment.load(MERGE)

	local into: { [string]: any } = { start = start, count = count }
	local alpha: { [string]: any } = { double = double, label = label }
	local beta: { [string]: any } = { base = base }

	Merge(into, { alpha, beta }, MODULE)

	-- Each member the table held, and each function of each part, under its own name and nothing else
	local expected: { [string]: any } = { start = start, count = count, double = double, label = label, base = base }
	for name: string, member: any in expected do
		if into[name] ~= member then
			return false, `After the merge {MODULE}.{name} is {into[name]}, not the function its file defines`
		end
	end

	for name: string in into do
		if expected[name] == nil then
			return false, `The merge put {MODULE}.{name} on the table, which no part defines`
		end
	end

	return true, nil
end
