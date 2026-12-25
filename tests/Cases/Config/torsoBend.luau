--[[
    Both entry points' checks take the shared table's hitShapes.bend as an
    optional number of degrees above 0 and at most 90, and refuse any other
    value, naming the key
--]]

--!strict
local Environment = require("../../Environment")

local CONFIG: string = "src/Config.luau"
local EXAMPLE: string = "tests/Fixtures/Config/Example.luau"
local KEY: string = "hitShapes.bend"

local TAKEN: { number } = { 0.5, 40, 90 }
local REFUSED: { any } = { 0, -40, 90.5, 0 / 0, math.huge, "40" }

return function (): (boolean, string | nil)
	local Config = Environment.load(CONFIG)
	local Example = Environment.load(EXAMPLE)

	-- Why either entry point refuses a shared table, or nil when both take it
	local function taken(shared: any): string?
		local server: boolean, serverFailure: any = pcall(Config.server, shared, Example.server())
		local client: boolean, clientFailure: any = pcall(Config.client, shared, Example.client())

		if not server then
			return `Config.server refused it: {serverFailure}`
		elseif not client then
			return `Config.client refused it: {clientFailure}`
		end

		return nil
	end

	if Example.get(Example.shared(), KEY) ~= nil then
		return false, `The example gives {KEY}, so nothing here leaves it out`
	end

	local problem: string? = taken(Example.shared())
	if problem then
		return false, `With no {KEY}, {problem}`
	end

	for _, value: number in TAKEN do
		local shared = Example.shared()
		Example.set(shared, KEY, value)

		problem = taken(shared)
		if problem then
			return false, `With a {KEY} of {value}, {problem}`
		end
	end

	for _, value: any in REFUSED do
		local shared = Example.shared()
		Example.set(shared, KEY, value)

		problem = Example.refusal(Config.server, `shared.{KEY}`, shared, Example.server())
			or Example.refusal(Config.client, `shared.{KEY}`, shared, Example.client())
		if problem then
			return false, `A {KEY} of {value}: {problem}`
		end
	end

	return true, nil
end
