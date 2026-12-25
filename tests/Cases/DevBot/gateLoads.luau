--[[
    G3's NPC loads and G8's two runs pass no fifth argument, so their bots'
    views go on the relay's workers, and Versus and the bounds probe pass
    serial, so theirs stay in process, each run of them alike
--]]

--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox: any = require("@lune/roblox") -- Its typedefs leave out implementMethod and the datatypes
local task = require("@lune/task")

local Harness = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local SCENARIOS: string = "dev/Server/Scenarios"
local DATATYPE: string = "^%u" -- A name Lune's library holds a Roblox datatype, Enum or Instance under
local SERIAL_ARGUMENT: number = 5 -- Run.run's serial, its fifth argument

-- Each scenario by its name, whether its runs pass serial, and the bot loads it runs, in order
type Load = { name: string, serial: boolean, runs: { string } }

-- Each call the stand-in Run was handed: the load and its serial
type Call = { load: string, serial: any }

-- Lune's Players has no GetPlayers, so it answers with the Players parented to it, as the engine's does
pcall(roblox.implementMethod, "Players", "GetPlayers", function (players: any): { any }
	local found: { any } = {}
	for _, child: any in players:GetChildren() do
		if child:IsA("Player") then
			table.insert(found, child)
		end
	end

	return found
end)

--[[
    A stand-in whose every member is a function giving the values it was made
    with
--]]

local function answering(...: any): any
	local given: { any } = table.pack(...)

	return setmetatable({}, {
		__index = function (): (...any) -> ...any
			return function (): ...any
				return table.unpack(given, 1, given.n)
			end
		end,
	})
end

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local Config: any = loaded.require(server.Bots.Config)
	local Parallel: any = loaded.require(server.Config.Parallel)

	-- Versus refuses with no real player in
	local player: any = roblox.Instance.new("Player")
	player.Name = "Viewer"
	player.Parent = dataModel:GetService("Players")

	local calls: { Call } = {}

	-- The bot run, which keeps each call and drives, and the harnesses and probes the scenarios hand it
	local results: { [any]: any } = {
		[server.Bots.Run] = {
			run = function (...: any): (boolean, string)
				local given: { any } = table.pack(...)
				table.insert(calls, { load = given[1], serial = given[SERIAL_ARGUMENT] })

				return true, `Bots {given[1]}: drove and cleaned up`
			end,
		},

		[server.Reveals] = answering(true, "openings"),
		[server.Hits] = answering(true, "hits"),
		[server.Bots.ClientLines] = {
			new = function (): any
				return { problems = {} }
			end,

			listen = function (): () -> ()
				return function () end
			end,

			probe = function (): any
				return {}
			end,
		},

		[server.Parallel.Settles] = answering({}),
		[server.Parallel.Bounds] = answering({}, {}),

		-- The dev place's shared config, which waits for Workspace.TestContent when required, as Lune's Workspace can't
		[dataModel:GetService("ReplicatedStorage").Shared.Dev.Config] = { step = {} },
	}

	local load: (target: any) -> any = Kit.loader(dataModel, {}, results, loaded.require)
	local loads: { Load } = {
		{ name = "BenchS3Npcs", serial = false, runs = { "S3Npcs" } },
		{ name = "BenchS4Npcs", serial = false, runs = { "S4Npcs" } },
		{ name = "LateReveals", serial = false, runs = { "G8" } },
		{ name = "HarnessesSmoke", serial = false, runs = { "G8" } },
		{ name = "Versus", serial = true, runs = Config.versus.scenarios },
		{ name = "ParallelBounds", serial = true, runs = Parallel.bounds.loads },
	}

	for _, each: Load in loads do
		local path: string = `{SCENARIOS}/{each.name}.luau`
		local scope: { [string]: any } = {}
		for name: string, value: any in roblox do
			if string.match(name, DATATYPE) then
				scope[name] = value
			end
		end

		scope.game = dataModel
		scope.script = server.Scenarios[each.name]
		scope.require = load
		scope.task = task
		scope.print = function () end

		table.clear(calls)
		local scenario: any = luau.load(fs.readFile(path), { debugName = path, environment = scope })()
		local ran: boolean, passed: any, said: any = pcall(scenario)
		if not ran or not passed then
			return false, `{each.name} gave {passed}, {said}`
		elseif #calls ~= #each.runs then
			return false, `{each.name} ran {#calls} bot loads, not {#each.runs}`
		end

		for index: number, call: Call in calls do
			local due: boolean? = nil
			if each.serial then
				due = true
			end

			if call.load ~= each.runs[index] or call.serial ~= due then
				return false, `{each.name}'s run {index} was {call.load} with serial {call.serial}, not {due}`
			end
		end
	end

	return true, nil
end
