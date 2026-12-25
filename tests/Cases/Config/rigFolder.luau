--[[
    The client's check takes rigFolder as an optional Instance, and refuses
    any other value, naming the key
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out Instance

local Environment = require("../../Environment")

local CONFIG: string = "src/Config.luau"
local EXAMPLE: string = "tests/Fixtures/Config/Example.luau"
local KEY: string = "rigFolder"

local REFUSED: { any } = { "Characters", 5, true, {} }

return function (): (boolean, string | nil)
	local Config = Environment.load(CONFIG)
	local Example = Environment.load(EXAMPLE)

	if Example.client()[KEY] ~= nil then
		return false, `The example gives {KEY}, so nothing here leaves it out`
	end

	local passed: boolean, failure: any = pcall(Config.client, Example.shared(), Example.client())
	if not passed then
		return false, `Config.client refused settings with no {KEY}: {failure}`
	end

	local given = Example.client()
	given[KEY] = roblox.Instance.new("Folder")

	passed, failure = pcall(Config.client, Example.shared(), given)
	if not passed then
		return false, `Config.client refused a Folder as {KEY}: {failure}`
	end

	for _, value: any in REFUSED do
		local client = Example.client()
		client[KEY] = value

		local problem: string? = Example.refusal(Config.client, `client.{KEY}`, Example.shared(), client)
		if problem then
			return false, `A {typeof(value)} as {KEY}: {problem}`
		end
	end

	return true, nil
end
