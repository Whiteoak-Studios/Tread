--[[
    A file split into a folder loads by its old path, as the folder's
    init.luau, and a path that is neither a file nor a folder's init.luau is
    refused, naming the path asked for
--]]

--!strict
local Environment = require("../../Environment")

local SPLIT: string = "tests/Fixtures/Environment/Nested.luau" -- No file: Nested is a folder holding an init.luau
local COUNTER: string = "ServerScriptService.Fixtures.Environment.Counter" -- What Nested/init.luau requires
local ABSENT: string = "tests/Fixtures/Environment/Absent.luau" -- Neither a file nor a folder
local BARE_FOLDER: string = "tests/Fixtures/Environment.luau" -- A folder with no init.luau, so no module

return function (): (boolean, string | nil)
	-- Nested/init.luau hands back its script.Parent.Counter, so the override there is what it returns
	local fake: { [string]: any } = { count = -1 }
	local nested: any = Environment.load(SPLIT, { [COUNTER] = fake })

	if nested ~= fake then
		return false, `{SPLIT} handed back {nested}, not what Nested/init.luau returns`
	end

	for _, path: string in { ABSENT, BARE_FOLDER } do
		local loaded: boolean, message: any = pcall(Environment.load, path)
		if loaded then
			return false, `{path} loaded, though neither a file nor a folder's init.luau holds it`
		end

		if string.find(`{message}`, path, 1, true) == nil then
			return false, `Loading {path} failed without naming it: {message}`
		end
	end

	return true, nil
end
