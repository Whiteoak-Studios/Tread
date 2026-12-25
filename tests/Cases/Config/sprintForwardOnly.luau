--[[
    Both entry points take the optional sprint direction flag, reject
    other types and include the choice in the shared settings handshake
--]]

--!strict
local Environment = require("../../Environment")

local CONFIG: string = "src/Config.luau"
local EXAMPLE: string = "tests/Fixtures/Config/Example.luau"
local PATH: string = "shared.step.sprintForwardOnly"

return function (): (boolean, string | nil)
	local Config: any = Environment.load(CONFIG)
	local Example: any = Environment.load(EXAMPLE)
	local shared: any = Example.shared()
	shared.step.sprintForwardOnly = nil
	Config.server(shared, Example.server())
	Config.client(shared, Example.client())

	local omitted: number = Config.hash(shared)
	shared.step.sprintForwardOnly = false
	Config.server(shared, Example.server())
	Config.client(shared, Example.client())

	local unrestricted: number = Config.hash(shared)
	shared.step.sprintForwardOnly = true
	Config.server(shared, Example.server())
	Config.client(shared, Example.client())

	local forward: number = Config.hash(shared)
	if forward == unrestricted or forward == omitted then
		return false, "The handshake missed a change in sprint direction"
	end

	for _, value: any in { 1, "true", {} } do
		shared.step.sprintForwardOnly = value
		local problem: string? = Example.refusal(Config.server, PATH, shared, Example.server())
			or Example.refusal(Config.client, PATH, shared, Example.client())
		if problem then
			return false, `A sprint flag of {value} gave {problem}`
		end
	end

	return true, nil
end
