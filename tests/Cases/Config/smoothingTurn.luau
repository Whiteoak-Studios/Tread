--[[
    The client's check takes smoothing.turn as an optional rate of 0 or
    more, and refuses any other value, naming the key
--]]

--!strict
local Environment = require("../../Environment")

local CONFIG: string = "src/Config.luau"
local EXAMPLE: string = "tests/Fixtures/Config/Example.luau"
local PATH: string = "smoothing.turn"

local TAKEN: { number } = { 0, 83.2 }
local REFUSED: { any } = { -0.5, 0 / 0, math.huge, "83.2", true }

return function (): (boolean, string | nil)
	local Config = Environment.load(CONFIG)
	local Example = Environment.load(EXAMPLE)

	if Example.get(Example.client(), PATH) ~= nil then
		return false, `The example gives {PATH}, so nothing here leaves it out`
	end

	local passed: boolean, failure: any = pcall(Config.client, Example.shared(), Example.client())
	if not passed then
		return false, `Config.client refused settings with no {PATH}: {failure}`
	end

	for _, value: number in TAKEN do
		local client = Example.client()
		Example.set(client, PATH, value)

		passed, failure = pcall(Config.client, Example.shared(), client)
		if not passed then
			return false, `Config.client refused a {PATH} of {value}: {failure}`
		end
	end

	for _, value: any in REFUSED do
		local client = Example.client()
		Example.set(client, PATH, value)

		local problem: string? = Example.refusal(Config.client, `client.{PATH}`, Example.shared(), client)
		if problem then
			return false, `A {PATH} of {value}: {problem}`
		end
	end

	return true, nil
end
