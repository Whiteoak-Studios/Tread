--[[
    Both swim pitches are optional. Each takes forward degrees from
    upright through horizontal and names its own key on refusal
--]]

--!strict
local Environment = require("../../Environment")

local CONFIG: string = "src/Config.luau"
local EXAMPLE: string = "tests/Fixtures/Config/Example.luau"
local PATHS: { string } = { "swimPitch", "firstPerson.swimPitch" }
local TAKEN: { number } = { 0, 32.5, 90 }
local REFUSED: { any } = { -1, 90.1, 0 / 0, math.huge, true, "90" }

return function (): (boolean, string | nil)
	local Config = Environment.load(CONFIG)
	local Example = Environment.load(EXAMPLE)
	local shared: any = Example.shared()
	local client: any = Example.client()
	Config.client(shared, client)

	for _, path: string in PATHS do
		assert(Example.get(client, path) == nil, `The example already sets {path}`)
		for _, degrees: number in TAKEN do
			Example.set(client, path, degrees)
			Config.client(shared, client)
		end

		for _, value: any in REFUSED do
			Example.set(client, path, value)
			local problem: string? = Example.refusal(Config.client, `client.{path}`, shared, client)
			if problem then
				return false, problem
			end
		end
		Example.set(client, path, nil)
	end

	return true, nil
end
