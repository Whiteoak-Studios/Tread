--[[
    Relay.start's asked port, required as answers is: refused while
    relay.workers is above 0 unless it is a function, and ignored at 0
--]]

--!strict
local Environment = require("../../Environment")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local WORKERS: number = 2
local NOT_A_PORT: number = 5 -- An asked port that is no function, which a relay with no workers ignores

return function (): (boolean, string | nil)
	-- The asked port: refused while relay.workers is above 0 unless it is a function, and ignored at 0
	for _, workers: number in { WORKERS, 0 } do
		local globals: any = Environment.load(GLOBALS)
		local tread: any = globals.game:GetService("ReplicatedStorage").Packages.Tread
		local Example: any = globals.require(globals.game:GetService("ServerScriptService").Fixtures.Config.Example)
		local shared: any = Example.shared()
		local server: any = Example.server()
		server.relay.workers = workers

		--[[
		    A port that never answers
		--]]

		local function nothing(): any
			return false
		end

		local asked: any = nil
		if workers == 0 then
			asked = NOT_A_PORT
		end

		local settings: any = {
			shared = shared,
			server = server,
			layout = globals.require(tread.Codec.Fields).compile(shared.fields),
		}
		local start: any = globals.require(tread.Server.Relay).start
		local started: boolean, refusal: any =
			pcall(start, settings, nothing, nothing, nothing, nothing, nothing, asked)

		if workers > 0 and (started or not string.find(`{refusal}`, "asked as a function", 1, true)) then
			return false, `Relay.start with workers and no asked port gave {started} {refusal}`
		elseif workers == 0 and not started then
			return false, `Relay.start with no workers refused an asked port that is no function: {refusal}`
		end
	end

	return true, nil
end
