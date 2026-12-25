--[[
    Merge stops at a name two parts define, or that a part shares with the
    module's table, naming the module and the name defined twice
--]]

--!strict
local Environment = require("../../Environment")

local MERGE: string = "src/Functions/Merge.luau"
local MODULE: string = "Mod"

local function start() end
local function double() end
local function twin() end

-- Why a merge of parts onto a table didn't stop naming the name given, or nil when it did
local function refusal(Merge: any, into: { [string]: any }, parts: { any }, name: string): string?
	local merged: boolean, message: any = pcall(Merge, into, parts, MODULE)
	local expected: string = `{MODULE}.{name} is defined twice`

	if merged then
		return `the merge took {MODULE}.{name} twice`
	elseif not string.find(`{message}`, expected, 1, true) then
		return `the merge stopped with something else: {message}`
	end

	return nil
end

return function (): (boolean, string | nil)
	local Merge: any = Environment.load(MERGE)

	-- 1) A name two parts define
	local failure: string? = refusal(Merge, { start = start }, { { double = double }, { double = twin } }, "double")
	if failure then
		return false, `Two parts defining double: {failure}`
	end

	-- 2) A name a part shares with the table
	failure = refusal(Merge, { start = start }, { { start = twin } }, "start")
	if failure then
		return false, `A part defining the table's own start: {failure}`
	end

	return true, nil
end
