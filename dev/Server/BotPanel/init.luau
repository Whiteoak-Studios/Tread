--[[
    The bot panel on the dev server: a player's spawns and clears of its own
    bots, each refused while a run could meet them, their views made on any
    relay workers, and the server's numbers and the split's once a second
--]]

--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Stats = game:GetService("Stats")
local Workspace = game:GetService("Workspace")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)
local Volt = require(Packages.Volt)

local Network = require(ReplicatedStorage.Shared.Network.Server)

local History = require(Packages.Tread.Server.History)
local Merge = require(Packages.Tread.Functions.Merge)
local Relay = require(Packages.Tread.Server.Relay)
local Tick = require(Packages.Tread.Server.Tick)

local Config = require(ServerScriptService.Server.Bots.Config)
local Fleet = require(ServerScriptService.Server.Bots.Fleet)
local Game = require(ServerScriptService.Server.Game)
local Run = require(ServerScriptService.Server.Bots.Run)
local Spawns = require(script.Spawns)
local Types = require(ServerScriptService.Server.Config.Types.BotPanel)
local Window = require(script.Window)

local CAP: number = require(ServerScriptService.Server.Config.BotPanel).cap
local INTERVAL: number = require(ServerScriptService.Server.Config.BotPanel).interval
local HOME_BEATS: number = require(ServerScriptService.Server.Config.BotPanel).homeBeats
local RATES: { spawn: Rate, clear: Rate, watch: Rate } = require(ServerScriptService.Server.Config.BotPanel).rates

-- The harness's whole map, which S2 spreads its bots over
local MAP: Config.Area = require(ServerScriptService.Server.Bots.Config.Scenarios).S2.groups[1].spawn

-- A second's, which every time shows in
local MILLISECONDS: number = require(ReplicatedStorage.Shared.Dev.Frames).MILLISECONDS
local NEWLINE: string = "\n"

type Area = Config.Area
type Behavior = Types.Behavior
type Key = Player | Volt.Bot
type Rate = { perSecond: number, burst: number }

-- The types callers name through the panel, which its types file holds
export type State = Types.State
export type Read = Types.Read
export type Finished = Types.Finished

local Building: boolean = false -- Whether a spawn is building, beside which nothing else spawns or clears
local LiveRun: (() -> string?)? = nil -- The live panel's run going, from the start
local Started: boolean = false

local Watchers: { [Player]: boolean } = {} -- The players whose panel shows
local Beats: RBXScriptConnection? = nil -- The window's Heartbeat listener, connected while anyone watches
local Frames: { number } = {} -- The window's Heartbeat intervals, milliseconds
local Elapsed: number = 0 -- The window's seconds
local Ticks: number = 0 -- The newest tick whose work was all done when the window opened
local Heads: { [string]: number } = {} -- Each stage's ring head when the window opened
local FinishHead: number = 0 -- And the finishes' ring head

local BotPanel = {}

--[[
    Why the server refuses a spawn of count bots, nil when it doesn't: the
    live run going first, then a spawn still building, a run's bots on the
    server, a count past the cap, and the panel's bots with it past the cap
--]]

function BotPanel.refusal(state: State, count: number): string?
	local running: string? = state.running
	if running then
		return `{running} is running on the live panel, so the panel spawns nothing until it ends`
	elseif state.building then
		return "a spawn is still building, so the next waits for it"
	elseif state.foreign > 0 then
		return `{state.foreign} bots a run made are on the server, so the panel spawns none beside them`
	elseif count < 1 or count % 1 ~= 0 then
		return `{count} is no count of bots, which is a whole number from 1`
	elseif count > CAP then
		return `a count of {count} is past the panel's cap of {CAP}`
	elseif state.made + count > CAP then
		return `{state.made} panel bots and {count} more would pass the panel's cap of {CAP}`
	end

	return nil
end

-- Whether the panel's bots are on the server or a spawn of them is building, beside which no run starts
function BotPanel.holds(): boolean
	return Spawns.made > 0 or Building
end

-- A new window from now: no frames yet, and the ticks done and each ring's head, any finishes' too, as they stand
local function open()
	Frames = {}
	Elapsed = 0
	Heads = {}

	-- With workers a held tick's finish is still to come, so the window that ends after it takes the tick
	if Run.workers() > 0 then
		Ticks = Run.settled()
		FinishHead = Tick.finishes().head
	else
		local ran: number = Tick.counts()
		Ticks = ran
	end

	for _, stage: Tick.Stage in Tick.stages() do
		Heads[stage.name] = stage.head
	end
end

--[[
    Each Heartbeat while anyone watches: its interval joins the window, and
    once the window spans the interval, a new one opens and the numbers over
    the one before go to every watcher with the panel's bots on the server
--]]

local function beat(delta: number)
	table.insert(Frames, delta * MILLISECONDS)
	Elapsed += delta

	if Elapsed < INTERVAL then
		return
	end

	-- A new window first, so a read that throws still leaves the next one empty
	local frames: { number } = Frames
	local elapsed: number = Elapsed
	local heads: { [string]: number } = Heads
	local opened: number = Ticks
	local finishHead: number = FinishHead
	open()

	-- With workers, each held tick's finish joins its total, up to the newest tick whose work is all done
	local finished: Finished? = nil
	if Run.workers() > 0 then
		finished = { ring = Tick.finishes(), head = finishHead, through = Ticks }
	end

	-- Stats.HeartbeatTime is in seconds, and the panel shows milliseconds
	local heartbeatTime: number = Stats.HeartbeatTime * MILLISECONDS
	local read: Read = Window.read(frames, elapsed, Tick.stages(), heads, Ticks - opened, finished)
	local numbers: string = Window.describe(read, heartbeatTime, #Players:GetPlayers(), #Fleet.entries())

	-- The window's Heartbeats from the tick loop's ring, as many as it has frames, the newest last
	local heartbeats: Tick.Heartbeats = Tick.heartbeats()
	local readout: Run.Readout = { times = {}, flags = {}, bots = {}, through = heartbeats.count - #frames, lost = 0 }
	Run.takeBeats(readout, heartbeats, nil)

	local split: boolean = Tick.splitOn()
	local inProcess: number, views: { number } = Relay.homes()
	local line: string = Window.splitLine(split, readout.flags, read.ticks, History.sendLagSeconds(), inProcess, views)
	local text: string = `{numbers}{NEWLINE}{line}`

	for player: Player in Watchers do
		Network.botStats.fire(player, Spawns.made, text, split)
	end
end

-- What a spawn ask meets now
local function state(): State
	local running: string? = nil
	local liveRun: (() -> string?)? = LiveRun
	if liveRun then
		running = liveRun()
	end

	return {
		running = running,
		building = Building,
		made = Spawns.made,
		foreign = math.max(#Fleet.entries() - Spawns.made, 0),
	}
end

--[[
    A player's ask to spawn bots, refused with the reason while a run could
    meet them or past the cap, and otherwise built over the whole map or the
    square radius studs either way of their character. On a server started
    with relay workers, the views made from before the build until the
    relay has run a tick after it go to the workers, so the bots' do and a
    real player's made later doesn't. Nothing else spawns or clears while
    it builds or waits for that run, whatever the build does
--]]

local function spawn(key: Key, count: number, behavior: Behavior, radius: number?)
	-- A Volt bot fires none of the dev scope's events, so whoever asked is a player
	local player: Player = key :: Player
	local refusal: string? = BotPanel.refusal(state(), count)
	if refusal then
		return Spawns.refuse(player, refusal)
	end

	-- The dev game's casts meet its test content, where the ground is
	local testContent: Instance? = Workspace:FindFirstChild("TestContent")
	if not testContent then
		return Spawns.refuse(player, "Workspace.TestContent is missing, so the panel finds no ground for the bots")
	end

	local area: Area = MAP
	if radius then
		local character: Tread.Character? = Game.characterOf(player)
		if not character then
			return Spawns.refuse(player, "you have no character to spawn the bots around")
		end

		-- A character that died or slept refuses the read
		local read: boolean, standing: Tread.State? = pcall(character.getState, character)
		if not read or not standing then
			return Spawns.refuse(
				player,
				"your character's state can't be read, so the bots have nowhere to spawn around"
			)
		end

		local across: number = 2 * radius -- The square's side, radius either way of the character
		area = { center = standing.root, size = Vector2.new(across, across) }
	end

	-- A view is made by the first relay run that lists its character, and a view never moves
	local homing: boolean = Run.workers() > 0
	if homing then
		Relay.useWorkers(true)
	end

	Building = true
	local built: boolean, failure: any = pcall(Spawns.build, player, area, count, behavior, testContent)

	if homing then
		local through: number = Tick.counts()
		local homed: boolean = Spawns.awaitRelay(through)
		Relay.useWorkers(false)

		if not homed then
			Spawns.refuse(
				player,
				`the relay ran no tick in {HOME_BEATS} Heartbeats, so the bots' views may be in process`
			)
		end
	end

	Building = false

	if not built then
		Spawns.refuse(player, `the spawn stopped part way, {Spawns.made} panel bots on the server: {failure}`)
	end
end

--[[
    A player's ask to remove every bot the panel made, refused while a
    spawn builds, while the panel has none, and while bots a run made share
    the fleet, which Clear would take too
--]]

local function clear(key: Key)
	local player: Player = key :: Player
	local foreign: number = #Fleet.entries() - Spawns.made

	if Building then
		return Spawns.refuse(player, "a spawn is still building, so Clear waits for it")
	elseif Spawns.made == 0 then
		return Spawns.refuse(player, "the panel has no bots on the server to clear")
	elseif foreign > 0 then
		return Spawns.refuse(player, `{foreign} bots a run made share the fleet, so Clear waits for the run to end`)
	end

	Spawns.made = 0

	for _, problem: string in Fleet.clear() do
		warn(`The bot panel's Clear left a problem: {problem}`)
	end
end

-- A player stops watching, their panel hidden or they left, and the window's listener goes with the last one
local function forget(key: Key)
	Watchers[key :: Player] = nil

	local beats: RBXScriptConnection? = Beats
	if beats and next(Watchers) == nil then
		beats:Disconnect()
		Beats = nil
	end
end

-- A player's panel showing or hidden, the first watcher opening a window and connecting its listener
local function watch(key: Key, shown: boolean)
	if not shown then
		return forget(key)
	end

	Watchers[key :: Player] = true

	if not Beats then
		open()
		Beats = RunService.Heartbeat:Connect(beat)
	end
end

--[[
    Binds the panel's asks at the dev game's own rates, each spawn on a
    thread of its own, and forgets each player who leaves, whose bots stay.
    running gives the live panel's run going. It runs once a server, and
    its listeners live as long as the server
--]]

function BotPanel.start(running: () -> string?)
	if Started then
		error("BotPanel.start runs once a server, and it has already run", 2)
	end

	Started = true
	LiveRun = running

	Network.rate("botSpawn", RATES.spawn.perSecond, RATES.spawn.burst)
	Network.rate("botClear", RATES.clear.perSecond, RATES.clear.burst)
	Network.rate("botWatch", RATES.watch.perSecond, RATES.watch.burst)

	Network.botSpawn.on(function (key: Key, count: number, behavior: Behavior, radius: number?)
		task.spawn(spawn, key, count, behavior, radius)
	end)

	Network.botClear.on(clear)
	Network.botWatch.on(watch)
	Network.onLeave(forget)
end

-- Every function a part lists is defined with its signature, and every function a file defines is listed
local _: Types.Own, _: Types.Window = BotPanel, Window
local _: typeof(BotPanel), _: typeof(Window) = BotPanel :: Types.Own, Window :: Types.Window

-- Each sibling's functions join the module's table, and a name defined twice stops the load
Merge(BotPanel, { Window }, "BotPanel")

return BotPanel :: Types.BotPanel
