--[[
    A queue's status line carries its title and the minutes its runs left
    take, and on the server each queue's ask runs its own names, one held
    twice run and kept twice, under its title on every line it tells
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Harness = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local LIVE: string = "dev/Server/Live.luau"
local GATES: string = "Run All + Gates"
local ALL: string = "Run all"
local FAILING: string = "BenchS3" -- The stand-in run that fails, in both queues
local CALIBRATION: string = "Calibration" -- What a queue's list calls its calibration
local CALIBRATED: string = "stand-in calibration" -- The stand-in calibration's line

type Callback = (...any) -> ()

-- One status line's figures and the line they must give
type Line = {
	title: string,
	names: { string },
	going: string?,
	left: number,
	kept: number,
	failed: number,
	line: string,
}

-- What one queue on the server left behind
type Drive = {
	ran: { string }, -- Each name the Runner was asked to run, in order
	lines: { string }, -- Each status line the server told, in order, a line told again in a row once
	kept: string, -- The last kept list it told
	saved: { [string]: any }, -- Each DataStore key's last value
	keys: { string }, -- Each key the store took, in order
	running: () -> string?, -- The run the server holds going
}

-- A gates-like list with a name held twice, its listed minutes 1.5, 7.5, 63, 7.5 and 0.2
local GATES_LIKE: { string } = { "BotsSmoke", "ClientCost", "LateRevealsHalves", "ClientCost", "ParallelProbe" }

-- A Run all-like list, its listed minutes 7.5, 31.5, 11 and 0.2
local ALL_LIKE: { string } = { "BenchS0", "LateReveals", "BenchWorkers", "ParallelProbe" }

local LINES: { Line } = {
	-- All five left: 1.5 + 7.5 + 63 + 7.5 + 0.2 = 79.7
	{
		title = GATES,
		names = GATES_LIKE,
		going = CALIBRATION,
		left = 5,
		kept = 0,
		failed = 0,
		line = `{GATES}: Calibration running, 5 left after it, about 80 min, 0 kept, 0 failed`,
	},

	-- The four after BotsSmoke: 7.5 + 63 + 7.5 + 0.2 = 78.2
	{
		title = GATES,
		names = GATES_LIKE,
		going = "BotsSmoke",
		left = 4,
		kept = 1,
		failed = 0,
		line = `{GATES}: BotsSmoke running, about 1.5 min, 4 left after it, about 78 min, 1 kept, 0 failed`,
	},

	-- The three after the first ClientCost: 63 + 7.5 + 0.2 = 70.7, its own 7.5 not among them
	{
		title = GATES,
		names = GATES_LIKE,
		going = "ClientCost",
		left = 3,
		kept = 2,
		failed = 1,
		line = `{GATES}: ClientCost running, about 7.5 min, 3 left after it, about 71 min, 2 kept, 1 failed`,
	},

	-- The one after the second ClientCost: 0.2, though the name stands earlier in the list too
	{
		title = GATES,
		names = GATES_LIKE,
		going = "ClientCost",
		left = 1,
		kept = 4,
		failed = 1,
		line = `{GATES}: ClientCost running, about 7.5 min, 1 left after it, about 0 min, 4 kept, 1 failed`,
	},

	-- None after the last
	{
		title = GATES,
		names = GATES_LIKE,
		going = "ParallelProbe",
		left = 0,
		kept = 5,
		failed = 1,
		line = `{GATES}: ParallelProbe running, about 0.2 min, 0 left after it, about 0 min, 5 kept, 1 failed`,
	},

	{
		title = GATES,
		names = GATES_LIKE,
		going = nil,
		left = 0,
		kept = 6,
		failed = 1,
		line = `{GATES} done: 6 kept, 1 failed`,
	},

	-- The three after BenchS0: 31.5 + 11 + 0.2 = 42.7
	{
		title = ALL,
		names = ALL_LIKE,
		going = "BenchS0",
		left = 3,
		kept = 1,
		failed = 0,
		line = `{ALL}: BenchS0 running, about 7.5 min, 3 left after it, about 43 min, 1 kept, 0 failed`,
	},

	{
		title = ALL,
		names = ALL_LIKE,
		going = nil,
		left = 0,
		kept = 5,
		failed = 0,
		line = `{ALL} done: 5 kept, 0 failed`,
	},
}

--[[
    The server's queue for one ask over stand-ins for its dev scope, bot
    panel, Runner, calibration, Output, players and DataStore, the stand-in
    Runner printing each run's verdict line before it returns
--]]

local function drive(ask: string): Drive
	local loaded: Harness.Loaded = Harness.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local shared: any = dataModel:GetService("ReplicatedStorage").Shared
	local player: any = roblox.Instance.new("Player")
	local output: Callback? = nil
	local onRun: Callback? = nil
	local Live: any = nil

	local driven: Drive = {
		ran = {},
		lines = {},
		kept = "",
		saved = {},
		keys = {},

		running = function (): string?
			return Live.running()
		end,
	}

	local services: { [string]: any } = {
		LogService = {
			MessageOut = {
				Connect = function (_: any, callback: Callback): any
					output = callback

					return {
						Disconnect = function (_: any)
							output = nil
						end,
					}
				end,
			},
		},

		Players = {
			GetPlayers = function (_: any): { any }
				return { player }
			end,
		},

		DataStoreService = {
			GetDataStore = function (_: any, _: string): any
				return {
					SetAsync = function (_: any, key: string, value: any)
						table.insert(driven.keys, key)
						driven.saved[key] = value
					end,
				}
			end,
		},
	}

	local place: any = {
		GetService = function (_: any, name: string): any
			return services[name] or dataModel:GetService(name)
		end,
	}

	local network: any = {
		rate = function (_: string, _: number, _: number) end,

		run = {
			on = function (callback: Callback): () -> ()
				onRun = callback

				return function () end
			end,
		},

		runReport = {
			fire = function (_: any, state: string, text: string)
				if state == "Queue" and driven.lines[#driven.lines] ~= text then
					table.insert(driven.lines, text)
				elseif state == "Kept" then
					driven.kept = text
				end
			end,
		},
	}

	local runner: any = {
		run = function (name: string): boolean
			table.insert(driven.ran, name)

			local passed: boolean = name ~= FAILING
			local verdict: string = passed and "PASS" or "FAIL"
			local say: Callback? = output
			if say then
				say(`Runner {verdict} {name}: stand-in`, roblox.Enum.MessageType.MessageOutput)
			end

			return passed
		end,
	}

	local results: { [any]: any } = {
		[shared.Network.Server] = network,
		[server.Runner] = runner,

		[server.BotPanel] = {
			holds = function (): boolean
				return false
			end,
		},

		[server.Calibration] = {
			run = function (): (boolean, string)
				return true, CALIBRATED
			end,
		},
	}

	Live = Kit.loader(place, { [server.Live] = LIVE }, results, loaded.require)(server.Live)
	Live.start()

	local listen: Callback? = onRun
	if listen then
		listen(player, ask)
	end

	return driven
end

-- Why one queue's drive on the server is wrong, nil when it is right
local function check(LiveRuns: any, ask: string, names: { string }): string?
	local driven: Drive = drive(ask)

	-- 1) The ask's own names, in order, each held twice run twice
	if table.concat(driven.ran, ",") ~= table.concat(names, ",") then
		return `{ask} ran {table.concat(driven.ran, ",")}`
	elseif driven.running() ~= nil then
		return `{ask} left {driven.running()} running`
	end

	-- 2) The kept list: the calibration, then every run's report, a name held twice kept twice
	local kept: { string } = { `1. {CALIBRATION} passed` }
	for index: number, name: string in names do
		local verdict: string = name ~= FAILING and "passed" or "failed"
		table.insert(kept, `{index + 1}. {name} {verdict}`)
	end

	if driven.kept ~= table.concat(kept, "\n") then
		return `{ask} kept:\n{driven.kept}`
	end

	-- 3) Every status line under the ask's title: the calibration's, each run's with the reports kept before it, then
	-- the end's, written out here
	local wanted: { string } = { LiveRuns.queueStatus(ask, names, CALIBRATION, #names, 0, 0) }
	local failures: number = 0
	for index: number, name: string in names do
		table.insert(wanted, LiveRuns.queueStatus(ask, names, name, #names - index, index, failures))
		if name == FAILING then
			failures += 1
		end
	end

	table.insert(wanted, `{ask} done: {#names + 1} kept, {failures} failed`)

	if table.concat(driven.lines, "\n") ~= table.concat(wanted, "\n") then
		return `{ask} told the status lines:\n{table.concat(driven.lines, "\n")}`
	end

	-- 4) Every report saved under the queue's start, its calibration's line under its title
	local started: string? = string.match(driven.keys[1] or "", "^(%d+)%-1$")
	if not started then
		return `{ask} saved its first report under {driven.keys[1]}`
	end

	local first: any = driven.saved[`{started}-1`]
	local calibration: string = `{ask} {started} calibration: {CALIBRATED}`
	local listed: any = driven.saved[started]
	if first ~= calibration then
		return `{ask}'s calibration was saved as {first}, not {calibration}`
	elseif type(listed) ~= "table" or #listed ~= #names + 1 then
		return `{ask}'s index key under {started} lists the wrong reports`
	end

	for index: number, name: string in names do
		if driven.saved[`{started}-{index + 1}`] == nil or listed[index + 1].name ~= name then
			return `{ask}'s report {index + 1}, {name}, was not saved in its place`
		end
	end

	return nil
end

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local LiveRuns: any = loaded.require(loaded.game:GetService("ReplicatedStorage").Shared.Dev.LiveRuns)

	if LiveRuns.GATES ~= GATES or LiveRuns.ALL ~= ALL then
		return false, `The queues' titles are {LiveRuns.ALL} and {LiveRuns.GATES}, not {ALL} and {GATES}`
	end

	-- 1) Each status line from the listed minutes, summed by hand above
	for _, each: Line in LINES do
		local line: string = LiveRuns.queueStatus(each.title, each.names, each.going, each.left, each.kept, each.failed)
		if line ~= each.line then
			return false, `The status line read {line}, not {each.line}`
		end
	end

	-- 2) Each ask on the server runs its own queue under its own title
	local queues: { { ask: string, names: { string } } } = {
		{ ask = GATES, names = LiveRuns.gates },
		{ ask = ALL, names = LiveRuns.queue },
	}

	for _, queue: { ask: string, names: { string } } in queues do
		local failure: string? = check(LiveRuns, queue.ask, queue.names)
		if failure then
			return false, failure
		end
	end

	-- 3) The gates queue holds a name twice, so the drive above ran and kept one twice
	local seen: { [string]: boolean } = {}
	local twice: boolean = false
	for _, name: string in LiveRuns.gates do
		twice = twice or seen[name] == true
		seen[name] = true
	end

	if not twice then
		return false, "The gates queue holds no name twice, so the case proves nothing of a name run twice"
	end

	return true, nil
end
