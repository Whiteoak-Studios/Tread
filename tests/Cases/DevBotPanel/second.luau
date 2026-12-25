--[[
    Once a second of Heartbeats has run, the bot panel sends its watcher the
    panel's bots, the server's numbers over that second with the split's
    line under them, and the split's state, and sends nothing before
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local BOT_PANEL: string = "dev/Server/BotPanel/init.luau"
local OPENED: number = 10 -- Ticks done as the window opened
local DONE: number = 30 -- And as its second ended, 20 in the window
local DELTAS: { number } = { 0.5, 0.25, 0.25 } -- Each Heartbeat's seconds, the last ending the second
local HEARTBEAT_TIME: number = 0.0015 -- Seconds, as Stats reads it
local SEND_LAG: number = 0.025 -- Seconds, the history's send term
local IN_PROCESS: number = 2 -- Views the relay holds in process
local VIEWS: { number } = { 3, 4 } -- And on each worker
local BOTS: number = 3 -- Bots the fleet holds
local TOTALS: { number } = { 0.004, 0.002 } -- Seconds, the tick stages' sum for each tick the stand-in run gives

-- Each stage's ring as the second ended, its head 0 as the window opened: decode ran twice since, 1 and 3 ms, and
-- antiEsp once, 0.5 ms, the 9 ms runs before the window
type Ring = { name: string, head: number, times: { number } }

local RINGS: { Ring } = {
	{ name = "decode", head = 2, times = { 0.001, 0.003, 0.009, 0.009 } },
	{ name = "antiEsp", head = 1, times = { 0.0005, 0.009, 0.009, 0.009 } },
}

local TEXT: string = table.concat({
	"3.0 Heartbeats a second, frame ms p50 250.000 p95 500.000",
	"Stats.HeartbeatTime 1.500 ms",
	"20 ticks, tick stages a tick ms p50 2.000 p95 4.000",
	"p95 ms: decode 3.000",
	"Beside them, p95 ms: antiEsp 0.500",
	"2 real players, 3 bots",
	"Split on: 2 of 20 ticks deferred, 10.0%; send term 25.000 ms; views 2 in process, 3/4 on the workers",
}, "\n")

type Callback = (...any) -> ()

-- One botStats send: the watcher, the panel's bots, the text and the split's state
type Sent = { player: any, made: number, text: string, split: boolean }

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local replicated: any = dataModel:GetService("ReplicatedStorage")
	local deferred: number = loaded.require(replicated.Packages.Tread.Server.Tick).DEFERRED

	local watcher: any = { Name = "Mike" }
	local listeners: { [string]: Callback } = {}
	local sent: { Sent } = {}
	local beat: Callback? = nil
	local ticks: number = OPENED

	-- The tick loop's rings, each with its head where the window opens it
	local stages: { any } = {}
	for _, ring: Ring in RINGS do
		table.insert(stages, { name = ring.name, times = ring.times, held = #ring.times, head = 0 })
	end

	-- A stand-in inbound endpoint that keeps its listener under name
	local function listen(name: string): any
		return {
			on = function (callback: Callback): () -> ()
				listeners[name] = callback
				return function () end
			end,
		}
	end

	local network: any = {
		rate = function (_: string, _: number, _: number) end,
		botSpawn = listen("botSpawn"),
		botClear = listen("botClear"),
		botWatch = listen("botWatch"),

		onLeave = function (_: Callback): () -> ()
			return function () end
		end,

		botStats = {
			fire = function (player: any, made: number, text: string, split: boolean)
				table.insert(sent, { player = player, made = made, text = text, split = split })
			end,
		},
	}

	local fleet: any = {
		entries = function (): { any }
			return table.create(BOTS, {})
		end,
	}

	-- The bot runs on a server with no relay workers: the window's Heartbeats' flags, two DEFERRED, and its totals
	local run: any = {
		workers = function (): number
			return 0
		end,

		takeBeats = function (readout: any, heartbeats: any, _: any)
			readout.flags = heartbeats.flags
		end,

		tickTotals = function (_: any, _: number, _: any, _: any): { number }
			return table.clone(TOTALS)
		end,
	}

	local tick: any = {
		DEFERRED = deferred,

		counts = function (): (number, number)
			return ticks, 0
		end,

		stages = function (): { any }
			return stages
		end,

		heartbeats = function (): any
			return { count = #DELTAS, flags = { deferred, 0, deferred } }
		end,

		splitOn = function (): boolean
			return true
		end,
	}

	local relay: any = {
		homes = function (): (number, { number })
			return IN_PROCESS, VIEWS
		end,
	}

	local history: any = {
		sendLagSeconds = function (): number
			return SEND_LAG
		end,
	}

	local runService: any = {
		Heartbeat = {
			Connect = function (_: any, callback: Callback): any
				beat = callback
				return { Disconnect = function () end }
			end,
		},
	}

	local players: any = {
		GetPlayers = function (_: any): { any }
			return { watcher, {} }
		end,
	}

	local panelGame: any = {
		GetService = function (_: any, name: string): any
			if name == "RunService" then
				return runService
			elseif name == "Stats" then
				return { HeartbeatTime = HEARTBEAT_TIME }
			elseif name == "Players" then
				return players
			end

			return dataModel:GetService(name)
		end,
	}

	local results: { [any]: any } = {
		[server.Game] = {},
		[server.Bots.Fleet] = fleet,
		[server.Bots.Run] = run,
		[replicated.Shared.Network.Server] = network,
		[replicated.Packages.Tread.Server.Tick] = tick,
		[replicated.Packages.Tread.Server.Relay] = relay,
		[replicated.Packages.Tread.Server.History] = history,
	}

	local BotPanel: any =
		Kit.loader(panelGame, { [server.BotPanel] = BOT_PANEL }, results, loaded.require)(server.BotPanel)
	BotPanel.start(function (): string?
		return nil
	end)

	listeners.botWatch(watcher, true)

	-- The second's work: the ticks it ran and each ring's runs
	ticks = DONE
	for index: number, ring: Ring in RINGS do
		stages[index].head = ring.head
	end

	local listening: Callback? = beat
	if not listening then
		return false, "Watching the panel connected no Heartbeat listener"
	end

	for index: number, delta: number in DELTAS do
		listening(delta)

		local due: number = index == #DELTAS and 1 or 0
		if #sent ~= due then
			return false, `After Heartbeat {index} of the second, the panel had sent {#sent} times, not {due}`
		end
	end

	local got: Sent = sent[1]
	if got.player ~= watcher or got.made ~= 0 or got.split ~= true then
		return false, `The send went to {got.player.Name} with {got.made} panel bots and the split {got.split}`
	elseif got.text ~= TEXT then
		return false, `The panel's text read:\n{got.text}`
	end

	return true, nil
end
