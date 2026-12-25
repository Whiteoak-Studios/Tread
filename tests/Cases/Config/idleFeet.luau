--[[
    Leaving idleFeet out keeps the old foot layer. When present its value
    must be a finite duration in seconds, including zero for an instant plant
--]]

--!strict
local Environment = require("../../Environment")

local CONFIG: string = "src/Config.luau"
local EXAMPLE: string = "tests/Fixtures/Config/Example.luau"
local KEY: string = "smoothing.idleFeet"
local VALID: { number } = { 0, 0.10 }
local INVALID: { any } = { -0.01, 0 / 0, math.huge, "0.10", true }

return function (): (boolean, string | nil)
	local Config = Environment.load(CONFIG)
	local Example = Environment.load(EXAMPLE)
	local shared = Example.shared()
	local client = Example.client()
	assert(Example.get(client, KEY) == nil, "The compatibility case must omit idleFeet")
	Config.client(shared, client)

	for _, value: number in VALID do
		Example.set(client, KEY, value)
		Config.client(shared, client)
	end

	for _, value: any in INVALID do
		Example.set(client, KEY, value)
		local problem: string? = Example.refusal(Config.client, "client.smoothing.idleFeet", shared, client)
		if problem then
			return false, problem
		end
	end
	return true, nil
end
