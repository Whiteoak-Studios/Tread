--[[
    Probes the limiter's busy time: with a player in, stamps every frame's
    events and a Heartbeat pair's deferred end, held or free, publishes
    each window's gaps and, held, sets its busy beside the limiter's
--]]

--!strict
--!nolint DeprecatedApi
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local BusyProbe = require(ServerScriptService.Server.BusyProbe)
local Histogram = require(ServerScriptService.Server.Limiter.Histogram)
local Limiter = require(ServerScriptService.Server.Limiter)

local JOIN: number = require(ServerScriptService.Server.Config.BusyProbe).join
local POLL: number = require(ServerScriptService.Server.Config.BusyProbe).poll
local SETTLE: number = require(ServerScriptService.Server.Config.BusyProbe).settle
local WINDOW: number = require(ServerScriptService.Server.Config.BusyProbe).window
local GAP: number = require(ServerScriptService.Server.Config.BusyProbe).gap
local WINDOWS: number = require(ServerScriptService.Server.Config.BusyProbe).windows
local FOLDER: string = require(ServerScriptService.Server.Config.BusyProbe).folder
local BINS: BusyProbe.Bins = require(ServerScriptService.Server.Config.BusyProbe).bins
local BINS_APART: number = require(ServerScriptService.Server.Config.BusyProbe).binsApart
local PAIR_SPIN_MS: number = require(ServerScriptService.Server.Config.BusyProbe).pairSpinMs
local MILLISECONDS_PER_SECOND: number = require(ReplicatedStorage.Shared.Dev.Frames).MILLISECONDS
local PAIR: number = 2 -- The Heartbeat handlers in the pair
local NAME: string = "BusyProbe" -- What each window is named and published under, before its mode and place
local HELD: string = "held" -- The mode with the limiter on
local FREE: string = "free" -- And with it off
local FIGURE: string = "%.3f" -- Each figure a line prints, to the thousandth
local LIST: string = ", " -- Between one figure and the next

-- What a run has running that its cleanup ends, whatever the run did
type Made = {
	connections: { RBXScriptConnection }, -- The open window's five handlers
	window: Limiter.Window?, -- The limiter's window open beside it, with the limiter on
}

local Stamped: number = 0 -- The Heartbeat pair's latest deferred stamp, 0 before the first

-- A figure to the thousandth
local function figure(value: number): string
	return string.format(FIGURE, value)
end

-- The pair's deferred stamp, a module function so queuing it makes no closure
local function stamp()
	Stamped = os.clock()
end

--[[
    workspace.SignalBehavior, or why it couldn't be read. Roblox's type
    definitions leave it out and a script's access to it is untraced, so
    it is read through any, inside a pcall
--]]

local function signalBehavior(): string
	local read: boolean, behavior: any = pcall(function ()
		return (workspace :: any).SignalBehavior
	end)

	return read and `{behavior}` or `unreadable, {behavior}`
end

-- Waits for a player, a look every POLL seconds until JOIN seconds pass, and gives whether one joined
local function joined(): boolean
	local deadline: number = os.clock() + JOIN

	while #Players:GetPlayers() == 0 do
		if os.clock() >= deadline then
			return false
		end

		task.wait(POLL)
	end

	return true
end

-- Disconnects the open window's handlers, as the window closes or as the run's cleanup ends a run that threw
local function disconnect(made: Made)
	for _, connection: RBXScriptConnection in made.connections do
		connection:Disconnect()
	end

	table.clear(made.connections)
end

--[[
    One of the Heartbeat pair. The first of the two to run in a frame notes
    which it was and queues the pair's stamp; the other spins PAIR_SPIN_MS
    and stamps its exit as the frame's Heartbeat exit
--]]

local function member(frame: BusyProbe.Frame, heartbeats: { number }, isA: boolean): (number) -> ()
	local spinSeconds: number = PAIR_SPIN_MS / MILLISECONDS_PER_SECOND

	return function (deltaTime: number)
		frame.heartbeats += 1

		if frame.heartbeats % PAIR == 1 then
			frame.aFirst = isA
			frame.deltaTime = deltaTime
			heartbeats[1] += 1

			-- task.defer makes a thread each frame, the one allocation a window makes
			task.defer(stamp)
			return
		end

		local ends: number = os.clock() + spinSeconds
		while os.clock() < ends do
			continue
		end

		frame.heartbeat = os.clock()
	end
end

--[[
    Stamps each frame for one window. PreSimulation closes the frame before
    with this one's start and that one's finish, the limiter's from its
    stamps or, free, the probe's entry and the pair's stamp, then opens this
--]]

local function connect(made: Made, probe: BusyProbe.Probe, held: boolean, heartbeats: { number })
	local frame: BusyProbe.Frame = {
		start = 0,
		entered = 0,
		preSimulation = 0,
		postSimulation = 0,
		heartbeat = 0,
		finish = 0,
		stamped = 0,
		deltaTime = 0,
		aFirst = false,
		preAnimations = 0,
		postSimulations = 0,
		heartbeats = 0,
	}

	-- The entry belongs to the frame PreSimulation opens next, so it waits here while the last frame is open
	local entered: number = 0
	local entries: number = 0

	table.insert(
		made.connections,
		RunService.PreAnimation:Connect(function ()
			entered = os.clock()
			entries += 1
		end)
	)

	table.insert(
		made.connections,
		RunService.PreSimulation:Connect(function ()
			-- Read first, so the close's own time falls in the new frame's simulation gap
			local clock: number = os.clock()
			local nextStart: number = entered
			local finish: number = Stamped

			if held then
				nextStart, finish = Limiter.stamps()
			end

			frame.finish = finish
			frame.stamped = Stamped
			BusyProbe.add(probe, frame, nextStart)

			frame.start = nextStart
			frame.entered = entered
			frame.preSimulation = clock
			frame.postSimulation = 0
			frame.heartbeat = 0
			frame.deltaTime = 0
			frame.aFirst = false
			frame.preAnimations = entries
			frame.postSimulations = 0
			frame.heartbeats = 0
			entries = 0
		end)
	)

	table.insert(
		made.connections,
		RunService.PostSimulation:Connect(function ()
			frame.postSimulation = os.clock()
			frame.postSimulations += 1
		end)
	)

	-- A then B, in the order connected, so aFirst shows whether Heartbeat runs its handlers in that order
	table.insert(made.connections, RunService.Heartbeat:Connect(member(frame, heartbeats, true)))
	table.insert(made.connections, RunService.Heartbeat:Connect(member(frame, heartbeats, false)))
end

--[[
    Reads one window: the probe's handlers and, held, a limiter window
    opened by hand over the same span, held open for WINDOW seconds, then
    published as JSON and printed, with each of its misses put in missed
--]]

local function measure(made: Made, folder: Instance, mode: string, index: number, missed: { string })
	local name: string = `{NAME} {mode} {index}`
	local held: boolean = mode == HELD
	local heartbeats: { number } = { 0 } -- The window's Heartbeats, in the one slot its handler counts into
	local opened: number = os.clock()
	local probe: BusyProbe.Probe = BusyProbe.new(Histogram, BINS, WINDOW, opened)

	made.window = held and Limiter.open(name) or nil
	connect(made, probe, held, heartbeats)

	task.wait(WINDOW)

	disconnect(made)
	local summary: BusyProbe.Summary = BusyProbe.summary(probe, heartbeats[1], os.clock() - opened)

	local window: Limiter.Window? = made.window
	made.window = nil
	local limiter: Limiter.Summary? = window and Limiter.close(window) or nil

	-- Selene's standard library has no version(), Roblox's global for the build it runs
	-- selene: allow(undefined_variable)
	local build: string = version()

	local value: StringValue = Instance.new("StringValue")
	value.Name = name
	value.Value = HttpService:JSONEncode({
		mode = mode,
		index = index,
		version = build,
		probe = summary,
		limiter = limiter,
	})
	value.Parent = folder

	print(BusyProbe.line(name, summary))

	if summary.late > 0 or summary.spilled > 0 or summary.uncovered > 0 then
		local left: string = `{summary.late} late, {summary.spilled} spilled and {summary.uncovered} uncovered`

		table.insert(missed, `{name} {left}`)
	end

	if not limiter then
		return
	end

	print(Limiter.line(limiter))

	-- Both are bin edges, so whole bins apart, read to the nearest against float error
	local probeMs: number = summary.sumMs.p50
	local limiterMs: number = limiter.busyMs.p50
	local apart: number = math.round(math.abs(probeMs - limiterMs) / BINS.width)
	local against: string = `{name} busy p50 {figure(probeMs)} ms against {figure(limiterMs)}`

	print(`{against} the limiter's, {apart} bins apart`)

	if apart > BINS_APART then
		table.insert(missed, `{against}, more than {BINS_APART} bins from the limiter's`)
	end
end

--[[
    The run: a player waited for, the settle, then each window with the gap
    between them. It fails on a late, spilled or uncovered frame or, held,
    a window's busy p50 past BINS_APART bins from the limiter's
--]]

local function drive(made: Made, folder: Instance, mode: string): (boolean, string)
	if not joined() then
		return false, `no player joined within {JOIN} s`
	end

	task.wait(SETTLE)

	local missed: { string } = {}
	for index: number = 1, WINDOWS do
		if index > 1 then
			task.wait(GAP)
		end

		measure(made, folder, mode, index, missed)
	end

	if #missed > 0 then
		return false, `{mode}, missed: {table.concat(missed, LIST)}`
	end

	local checked: string = mode == HELD and `, each busy p50 within {BINS_APART} bins of the limiter's` or ""

	return true, `{mode}, {WINDOWS} windows read with no late, spilled or uncovered frame{checked}`
end

-- ServerStorage's folder each window is published in, made if missing
local function publishing(): Instance
	local found: Instance? = ServerStorage:FindFirstChild(FOLDER)
	if found then
		return found
	end

	local folder: Folder = Instance.new("Folder")
	folder.Name = FOLDER
	folder.Parent = ServerStorage

	return folder
end

return function (): (boolean, string | nil)
	local mode: string = Limiter.on() and HELD or FREE
	local made: Made = { connections = {}, window = nil }
	print(`{NAME}: workspace.SignalBehavior {signalBehavior()}`)

	local ran: boolean, passed: any, line: any = pcall(drive, made, publishing(), mode)

	-- Every handler is disconnected here on every path, a throw included, so none outlives the run
	disconnect(made)

	-- A window a throw left open is closed, so the limiter stops counting it
	local window: Limiter.Window? = made.window
	if window then
		Limiter.close(window)
	end

	if not ran then
		return false, `the run threw: {passed}`
	end

	print(`{NAME}: {line}`)

	return passed, line
end
