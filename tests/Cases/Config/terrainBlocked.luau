--[[
    A server may omit its heightfield or give a synchronous function.
    Neither validation nor hashing should call it and neither the shared
    nor the client configuration accepts it
--]]

--!strict
local Environment = require("../../Environment")

local EXAMPLE: string = "tests/Fixtures/Config/Example.luau"
local CONFIG: string = "src/Config.luau"
local PATH: string = "server.antiEsp.terrainBlocked"

return function (): (boolean, string?)
	local Config = Environment.load(CONFIG)
	local Example = Environment.load(EXAMPLE)
	local shared = Example.shared()
	local server = Example.server()
	local client = Example.client()
	local hash: number = Config.hash(shared)

	Config.server(shared, server)
	server.antiEsp.include = {}
	local function provider(): boolean
		error("A settings check called the provider")
	end

	server.antiEsp.terrainBlocked = provider
	Config.server(shared, server)
	if Config.hash(shared) ~= hash then
		return false, "The server callback changed the shared hash"
	end

	for _, bad: any in { false, true, "blocked", {}, 0 } do
		server.antiEsp.terrainBlocked = bad
		local problem: string? = Example.refusal(Config.server, PATH, shared, server)
		if problem then
			return false, problem
		end
	end

	client.terrainBlocked = provider
	local clientError: string? = Example.refusal(Config.client, "client.terrainBlocked", shared, client)
	shared.terrainBlocked = provider
	local sharedError: string? = Example.refusal(Config.server, "shared.terrainBlocked", shared, Example.server())

	return not (clientError or sharedError), clientError or sharedError
end
