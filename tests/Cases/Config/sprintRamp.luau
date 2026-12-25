--[[
    The sprint ramp shares a byte with crouch progress. Both entry points
    accept an omitted or instant ramp, and check the same timing bounds
--]]

--!strict
local Environment = require("../../Environment")

local CONFIG: string = "src/Config.luau"
local EXAMPLE: string = "tests/Fixtures/Config/Example.luau"
local PATH: string = "shared.step.sprintRamp"
local LIMIT: number = 255 / 20 -- Ticks the stride byte holds at the example's rate
local INVALID: { any } = { -0.1, math.huge, 0 / 0, LIMIT + 0.001, "0.5", true }

return function (): (boolean, string | nil)
	local Config: any = Environment.load(CONFIG)
	local Example: any = Environment.load(EXAMPLE)
	local shared: any = Example.shared()
	shared.step.sprintRamp = nil
	Config.server(shared, Example.server())
	Config.client(shared, Example.client())

	local omitted: number = Config.hash(shared)
	for _, seconds: number in { 0, 0.5, LIMIT } do
		shared.step.sprintRamp = seconds
		Config.server(shared, Example.server())
		Config.client(shared, Example.client())
		if Config.hash(shared) == omitted then
			return false, `The handshake ignored the {seconds} s ramp`
		end
	end

	for _, value: any in INVALID do
		shared.step.sprintRamp = value
		local problem: string? = Example.refusal(Config.server, PATH, shared, Example.server())
			or Example.refusal(Config.client, PATH, shared, Example.client())
		if problem then
			return false, `A ramp of {value} gave {problem}`
		end
	end

	return true, nil
end
