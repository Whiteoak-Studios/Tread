--[[
    A gate load puts its bots' views on the relay's workers unless it is
    serial, fails when one of them missed the workers it asked for, and its
    mode line names the split and the clocks, on a server booted any way
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out implementMethod and the datatypes
local serde = require("@lune/serde")

local Harness = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local RUN: string = "dev/Server/Bots/Run.luau"
local LOAD: string = "S0" -- The bot harness's load with no bodies, so a run of it lays no floor and builds no bot
local LABEL: string = "Bots S0 seed 1" -- Its one seed's label, unmarked whatever its mode
local WORKERS: number = 4 -- The relay workers a gate server started
local CALIBRATION: string = "native loop µs a pass of 1024 B p50/p95 13.310/16.091"
local DROVE: string = `{LABEL}: drove and cleaned up`
local MISSED: string = "149 of its bots' views stayed in process, though it asked for the 4 relay workers"

-- One seed whose warm-up and window end at once, so the run reads nothing between its mode line and its check
local TIMING: { [string]: any } = { seeds = { 1 }, warmup = 0, window = 0, interval = 1 }

-- What Run.missed is asked, with what it says, nil for nothing missed
type Miss = { asked: boolean, started: number, inProcess: number, real: number, said: string? }

local MISSES: { Miss } = {
	-- The real player's view alone in process, as a gate load leaves it
	{ asked = true, started = WORKERS, inProcess = 1, real = 1, said = nil },
	{ asked = true, started = WORKERS, inProcess = 150, real = 1, said = MISSED },
	-- A server with no workers, which runs the load serial
	{ asked = true, started = 0, inProcess = 150, real = 1, said = nil },
	-- A serial load
	{ asked = false, started = WORKERS, inProcess = 150, real = 1, said = nil },
}

-- One run of the load: its fifth argument, the server's workers, split and clocks, the views the relay homed, and
-- the relay mode it set in order, its mode line, and what it gives
type Drive = {
	kind: string,
	serial: boolean?,
	workers: number?, -- nil for a server that started none
	split: boolean,
	clocks: boolean,
	inProcess: number,
	views: { number },
	asks: string,
	mode: string,
	passed: boolean,
	said: string,
}

-- The mode line's clauses: the workers the server started and whether this load runs on them, then the split
local GATE_HEAD: string = `{LABEL} mode: 4 relay workers started, on for this load`
local SERIAL_HEAD: string = `{LABEL} mode: 4 relay workers started, off for this load`
local UNBOOTED_HEAD: string = `{LABEL} mode: no relay workers started, so this load, which asked for them, runs serial`
local CLOCKS: string = "; 60 Hz simulation, 20 Hz relay; diagnostics off"
local SPLIT_ON: string = "split on, relay clocks off"

local GATE_MODE: string = `{GATE_HEAD}; views 1 in process, 0/0/0/0 on the workers; {SPLIT_ON}`
local SERIAL_MODE: string = `{SERIAL_HEAD}; views 150 in process, 0/0/0/0 on the workers; {SPLIT_ON}`
local MISSED_MODE: string = `{GATE_HEAD}; views 150 in process, 0/0/0/0 on the workers; {SPLIT_ON}`
local UNBOOTED_MODE: string = `{UNBOOTED_HEAD}; views 150 in process; split off, relay clocks on`

local DRIVES: { Drive } = {
	{
		kind = "with no fifth argument on a gate server",
		serial = nil,
		workers = WORKERS,
		split = true,
		clocks = false,
		inProcess = 1,
		views = { 0, 0, 0, 0 },
		asks = "true,false",
		mode = GATE_MODE,
		passed = true,
		said = DROVE,
	},
	{
		kind = "serial on a gate server",
		serial = true,
		workers = WORKERS,
		split = true,
		clocks = false,
		inProcess = 150,
		views = { 0, 0, 0, 0 },
		asks = "false,false",
		mode = SERIAL_MODE,
		passed = true,
		said = DROVE,
	},
	{
		kind = "with its bots' views missing the workers",
		serial = nil,
		workers = WORKERS,
		split = true,
		clocks = false,
		inProcess = 150,
		views = { 0, 0, 0, 0 },
		asks = "true,false",
		mode = MISSED_MODE,
		passed = false,
		said = `{LABEL}: {MISSED}`,
	},
	{
		kind = "on a server not booted for the gates",
		serial = nil,
		workers = nil,
		split = false,
		clocks = true,
		inProcess = 150,
		views = {},
		asks = "",
		mode = UNBOOTED_MODE,
		passed = true,
		said = DROVE,
	},
}

-- Encode the window's real server-only report with Lune's JSON writer
pcall(roblox.implementMethod, "HttpService", "JSONEncode", function (_: any, value: any): string
	return serde.encode("json", value)
end)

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
    An instance of a class under a name, in a parent unless one of that name
    is there
--]]

local function ensure(className: string, name: string, parent: any)
	if parent:FindFirstChild(name) == nil then
		local instance: any = roblox.Instance.new(className)
		instance.Name = name
		instance.Parent = parent
	end
end

return function (): (boolean, string | nil)
	-- 1) What a load whose bots asked for the workers missed of them
	local loaded: Harness.Loaded = Harness.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local packages: any = dataModel:GetService("ReplicatedStorage").Packages
	local world: any = dataModel:GetService("Workspace")
	local Tick: any = loaded.require(packages.Tread.Server.Tick)

	-- The real player whose view stays in process, and the test content and terrain a run's casts take
	ensure("Player", "Viewer", dataModel:GetService("Players"))
	ensure("Folder", "TestContent", world)
	ensure("Terrain", "Terrain", world)

	-- The server as a variant boots it, the views the relay homed, and the relay mode each run set, in order
	local settings: any = {}
	local homes: { inProcess: number, views: { number } } = { inProcess = 0, views = {} }
	local asks: { string } = {}
	local printed: { string } = {}

	local handle: any = {
		stats = function (): any
			return { npcs = 0 }
		end,

		onReport = function (): () -> ()
			return function () end
		end,

		getAll = function (): { any }
			return {}
		end,
	}

	local results: { [any]: any } = {
		[server.Game] = {
			get = function (): (any, any, any)
				local step: any = { radius = 1, standing = 5, walk = 16, crouch = 8, sprint = 24 }
				return handle, { step = step, rates = { simulation = 60, relay = 20 } }, settings
			end,
		},

		[server.Bots.Fleet] = {
			start = function (): any
				return { simulation = 60, relay = 20 }
			end,

			entries = function (): { any }
				return {}
			end,

			onTick = function (): () -> ()
				return function () end
			end,

			clear = function (): { string }
				return {}
			end,
		},

		[server.Calibration] = {
			run = function (): (boolean, string)
				return true, CALIBRATION
			end,
		},

		[packages.Tread.Server.Relay] = {
			CLOCKS = {},

			useWorkers = function (on: boolean)
				table.insert(asks, tostring(on))
			end,

			homes = function (): (number, { number }, number)
				return homes.inProcess, homes.views, #homes.views
			end,
		},
	}

	-- Lune holds neither cast's params, which a run makes before it lays its floors
	local params: any = {
		new = function (): any
			return {}
		end,
	}

	-- The run and the files beside it, with Lune's missing params and a print that keeps each line
	local globals: { [string]: any } = {
		RaycastParams = params,
		OverlapParams = params,
		print = function (line: string)
			table.insert(printed, line)
		end,
	}

	local Run: any =
		Kit.loader(dataModel, { [server.Bots.Run] = RUN }, results, loaded.require, globals)(server.Bots.Run)

	for _, miss: Miss in MISSES do
		local said: string? = Run.missed(miss.asked, miss.started, miss.inProcess, miss.real)
		if said ~= miss.said then
			local asked: string = `{miss.asked}, {miss.started}, {miss.inProcess}, {miss.real}`
			return false, `Run.missed({asked}) said {said}, not {miss.said}`
		end
	end

	-- 2) A run of the load each way, through the real Run.run
	for index: number, drive: Drive in DRIVES do
		settings.relay = { changes = true, workers = drive.workers, clocks = drive.clocks }
		settings.tiers = {}
		settings.relevancy = { leave = 1000 }
		homes.inProcess = drive.inProcess
		homes.views = drive.views
		table.clear(asks)
		table.clear(printed)
		Tick.useSplit(drive.split)

		local ran: boolean, passed: any, said: any = pcall(Run.run, LOAD, TIMING, nil, nil, drive.serial)
		local mode: string? = nil
		for _, line: string in printed do
			if string.find(line, `{LABEL} mode: `, 1, true) == 1 then
				mode = line
			end
		end

		if not ran then
			return false, `A run {drive.kind} threw: {passed}`
		elseif passed ~= drive.passed or said ~= drive.said then
			return false, `A run {drive.kind} gave {passed}, {said}`
		elseif table.concat(asks, ",") ~= drive.asks then
			return false, `A run {drive.kind} set the relay's workers {table.concat(asks, ",")}, not {drive.asks}`
		elseif mode ~= `{drive.mode}{CLOCKS}` then
			return false, `A run {drive.kind} printed the mode line:\n{mode}\nnot:\n{drive.mode}{CLOCKS}`
		end

		local reports: any = dataModel:GetService("ServerStorage").BenchmarkWindows
		local report: any = serde.decode("json", reports:FindFirstChild(`{index} {LABEL}`).Value)
		if report.complete ~= false or report.settings.simulation ~= 60 or report.settings.relay ~= 20 then
			return false, `A run {drive.kind} did not mark the empty window incomplete at 60/20`
		end
	end

	return true, nil
end
