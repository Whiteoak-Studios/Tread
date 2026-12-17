--[[
    The client's check takes bend as an optional number of degrees above 0
    and at most 90, and refuses any other value, naming the key
--]]

--!strict
local Environment = require("../../Environment")

local CONFIG: string = "src/Config.luau"
local EXAMPLE: string = "tests/Fixtures/Config/Example.luau"
local KEY: string = "bend"

local TAKEN: { number } = { 0.5, 40, 90 }
local REFUSED: { any } = { 0, -40, 90.5, 0 / 0, math.huge, "40" }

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

	for _, value: number in TAKEN do
		local client = Example.client()
		client[KEY] = value

		passed, failure = pcall(Config.client, Example.shared(), client)
		if not passed then
			return false, `Config.client refused a {KEY} of {value}: {failure}`
		end
	end

	for _, value: any in REFUSED do
		local client = Example.client()
		client[KEY] = value

		local problem: string? = Example.refusal(Config.client, `client.{KEY}`, Example.shared(), client)
		if problem then
			return false, `A {KEY} of {value}: {problem}`
		end
	end

	return true, nil
end
