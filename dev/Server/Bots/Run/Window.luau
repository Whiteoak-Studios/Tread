--[[
    A run's window: Tread's stats read each interval beside the server's
    frames and the tick loop's rings, each read printed as it comes, then
    the window's closing lines, its summary and the figures they carry
--]]

--!strict
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Stats = game:GetService("Stats")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)
local Volt = require(Packages.Volt)

local AntiEsp = require(Packages.Tread.Server.AntiEsp)
local Commands = require(Packages.Tread.Server.Commands)
local Diagnostics = require(Packages.Tread.Server.Diagnostics)
local Stages = require(Packages.Tread.Server.Stages)
local Tick = require(Packages.Tread.Server.Tick)

local Common = require(script.Parent.Common)
local Compare = require(ServerScriptService.Server.Bots.Compare)
local Config = require(ServerScriptService.Server.Bots.Config)
local Figures = require(script.Parent.Figures)
local Fleet = require(ServerScriptService.Server.Bots.Fleet)
local Frames = require(ReplicatedStorage.Shared.Dev.Frames)
local Game = require(ServerScriptService.Server.Game)
local Lines = require(script.Parent.Lines)
local Lists = require(script.Parent.Lists)
local Reads = require(script.Parent.Reads)
local Report = require(script.Parent.Report)
local Rings = require(script.Parent.Rings)
local Setup = require(script.Parent.Setup)
local Types = require(ServerScriptService.Server.Bots.Config.Types.Run)
local Viewers = require(script.Parent.Viewers)

local BOTS_STAGE: string = require(ServerScriptService.Server.Bots.Config).stage
local MILLISECONDS: number = Frames.MILLISECONDS -- A second's, which stage times print in
local FIGURE: string = "%.3f" -- Each stats figure and stage time as the summaries print it
local SEPARATOR: string = "; " -- Between the parts of one line

type Figures = Compare.Figures
type Made = Types.Made
type Memory = Types.Memory
type Near = Types.Near
type Readout = Types.Readout
type Sampled = Types.Sampled
type Samples = Types.Samples
type Scenario = Config.Scenario
type Stuck = Types.Stuck
type Taken = Types.Taken
type Timing = Config.Timing
type Walked = Types.Walked

local Window = {}

-- Where a character's root stands, nil for none or for one whose state refuses the read, as a destroyed one's does
local function rootOf(character: Tread.Character?): Vector3?
	if not character then
		return nil
	end

	local read: boolean, state: Tread.State? = pcall(character.getState, character)
	if not read or not state then
		return nil
	end

	return state.root
end

-- Each figure's percentiles over the window, in one line
local function summary(samples: Samples, smoke: boolean): string
	local names: { string } = {}
	for name: string in samples do
		if Report.panel(name, smoke) then
			table.insert(names, name)
		end
	end

	table.sort(names)

	local parts: { string } = {}
	for _, name: string in names do
		table.insert(parts, `{name} {Lists.spread(samples[name], FIGURE)}`)
	end

	return table.concat(parts, SEPARATOR)
end

-- The tick's stage of that name, nil while the tick has none
local function stageNamed(name: string): Tick.Stage?
	for _, stage: Tick.Stage in Tick.stages() do
		if stage.name == name then
			return stage
		end
	end

	return nil
end

--[[
    The window: the relay's mode line, then Tread's stats read once each
    interval with the real player count and each real player's bytes over
    the last second beside it, each read printed as it comes, the bytes in
    each real player and bot sent since the last read and the stuck
    reports, the server's frames, every finished tick's summed stages and
    finish, Tread's time each Heartbeat, the counts, the relay's clocks
    while on, verdict memory's counts, anti-ESP's near rechecks and the
    commands lazy decode skipped, their lines printed after, then the
    percentiles of every stats figure, every figure's samples and the
    figures the lines carry. Given a step half's load point, it also takes
    the interval of each Heartbeat after one a tick began in, and where the
    real player's character stood from the point and how far it walked read
    to read. It ends on its own deadline
--]]

function Window.window(
	label: string,
	scenario: Scenario,
	timing: Timing,
	made: Made,
	asked: boolean,
	point: Vector3?,
	previous: Stages.Counts
): (string, Samples, Figures)
	local server: Tread.Server, shared: Tread.Shared, settings: Tread.ServerSettings = Game.get()
	local Network = require(Packages.Tread.Network.Server) -- Tread's own scope, which each viewer's bytes are counted on
	local samples: Samples = {}
	local rates: Samples = {}
	local sampled: Sampled = { frames = {}, heartbeatTimes = {}, physicsTimes = {}, dataSend = {} }
	local totals: { number } = {}
	local finishes: { number } = {}
	local dropped: number = 0
	local counted: number = Rings.settled()
	local readout: Readout = { times = {}, flags = {}, bots = {}, through = Tick.heartbeats().count, lost = 0 }
	local tickFrames: { number } = {}
	local before: number? = nil -- The tick loop's count as this frame's simulation began, set only in a step half
	local character: Tread.Character? = nil
	local walked: Walked? = nil

	local mode: string = Setup.mode(label, asked)
	local detailed: boolean = ServerScriptService.Server:GetAttribute("Wave1Diagnostics") == true
	local ratesLine: string = `{shared.rates.simulation} Hz simulation, {shared.rates.relay} Hz relay`
	print(`{mode}{SEPARATOR}{ratesLine}{SEPARATOR}diagnostics {Common.onOff(detailed)}`)

	if detailed then
		Diagnostics.start()
		made.stopDiagnostics = Diagnostics.stop
	end

	local started: number = os.clock()
	local deadline: number = started + timing.window
	local skippedBefore: number = Commands.skipped()
	local keptBefore: number, boxRaysBefore: number = AntiEsp.memory()
	local memory: Memory = { kept = keptBefore, boxRays = boxRaysBefore }
	local checksBefore: number, gapsBefore: number = AntiEsp.near()
	local near: Near = { checks = checksBefore, seconds = gapsBefore }
	local stalled: boolean = false
	local second: number = 0
	local stuck: Stuck = { total = 0, reads = 0, first = 0, last = 0, seconds = 0 }

	-- Each real player's and bot's bytes in at its last read, kept from the window's start, and the bots, all built by
	-- now, a join storm's included
	local seen: { [any]: number } = {}
	local bots: { any } = {}
	for bot: Volt.Bot in made.groups do
		table.insert(bots, bot)
	end

	-- Reuse the upstream read of the same scope. Volt bots have table keys, never Player instances
	local launched: Viewers.Window = Viewers.new()
	local function bytesIn(key: any): number
		local counters: Volt.Stats = Network.stats(key)
		if typeof(key) == "Instance" then
			Viewers.take(launched, key, os.clock(), second, counters)
		end

		return counters.bytesIn
	end

	Reads.upstream(seen, Players:GetPlayers(), bots, bytesIn, nil, samples)

	-- Disconnected as the window closes, or by the run's removal of all it made should the window throw
	local beats: RBXScriptConnection = RunService.Heartbeat:Connect(function (delta: number)
		table.insert(sampled.frames, delta * MILLISECONDS)
		table.insert(sampled.heartbeatTimes, Stats.HeartbeatTime)
		table.insert(sampled.physicsTimes, Stats.PhysicsStepTime)

		-- A Heartbeat's interval holds the last frame's work, the loop's Heartbeat counted before this one's began
		if before then
			if Rings.ticked(Tick.heartbeats(), before) then
				table.insert(tickFrames, delta * MILLISECONDS)
			end

			before = nil
		end
	end)

	made.beats = beats

	-- Read before each frame's Heartbeat, so the pairing holds whichever runs first, the loop's handler or the sampler
	if point then
		sampled.tickFrames = tickFrames
		made.steps = RunService.PreSimulation:Connect(function ()
			before = Tick.heartbeats().count
		end)

		character = Common.followed(server)
		local root: Vector3? = rootOf(character)
		if root then
			walked = { from = (root - point).Magnitude, moved = 0, last = root }
		end
	end

	while os.clock() < deadline do
		task.wait(timing.interval)
		second += 1

		local stats: { [string]: any } = server:stats()
		local current: Stages.Counts = Stages.counts()
		Reads.counts(stats, rates, previous, current)
		previous = current
		if detailed then
			Diagnostics.sample()
		end

		local viewers: { [string]: number } = {}
		local real: { Player } = Players:GetPlayers()

		Lists.push(samples, "realPlayers", #real)
		for _, player: Player in real do
			local sent: number = Network.traffic(player)
			viewers[player.Name] = sent
			Lists.push(samples, "viewerBytes", sent)
		end

		-- The character the window opened with, until it refuses the read
		if walked then
			local root: Vector3? = rootOf(character)
			if root then
				walked.moved += (root - walked.last).Magnitude
				walked.last = root
			end
		end

		for name: string, value: any in stats do
			if type(value) == "number" then
				Lists.push(samples, name, value)
			end
		end

		for name: string, times: any in stats.stages do
			Lists.push(samples, `{name}Ms`, times.last * MILLISECONDS)
			Lists.push(samples, `{name}P95Ms`, times.p95 * MILLISECONDS)
		end

		Reads.clocks(stats, samples)
		Reads.upstream(seen, real, bots, bytesIn, stats, samples)
		Reads.stuck(stuck, stats.reports)

		local kept: number, boxRays: number = AntiEsp.memory()
		Reads.memory(memory, kept, boxRays, stats.ticks, rates)

		local checks: number, gaps: number = AntiEsp.near()
		Reads.near(near, checks, gaps, stats.seconds, rates)

		local relayDropped: any = stats.relayDropped
		if type(relayDropped) == "number" then
			dropped += relayDropped
		end

		-- The ticks finished since the last read, each one's stages and any finish summed from their rings, and each
		-- Heartbeat since with the bots' stage's share
		local through: number = Rings.settled()
		for _, total: number in Rings.tickTotals(Tick.stages(), through - counted, Tick.finishes(), through) do
			table.insert(totals, total * MILLISECONDS)
		end

		for _, time: number in Rings.finishTimes(Tick.finishes(), counted, through) do
			table.insert(finishes, time * MILLISECONDS)
		end

		counted = through
		Rings.takeBeats(readout, Tick.heartbeats(), stageNamed(BOTS_STAGE))
		table.insert(sampled.dataSend, Stats.DataSendKbps)

		local counts: string = `real players {#real}, viewers {HttpService:JSONEncode(viewers)}`
		print(`{label} second {second}: {counts}, stats {HttpService:JSONEncode(stats)}`)

		-- A hitch half way through, once, as a live server's would come
		local stall: number? = scenario.stall
		if stall and not stalled and os.clock() - started >= timing.window / 2 then
			stalled = true
			Fleet.stall(stall)
		end
	end

	local elapsed: number = os.clock() - started
	local diagnostics: { [string]: number }? = nil
	if detailed then
		diagnostics = Diagnostics.finish()
		made.stopDiagnostics = nil
	end
	local skipped: number = Commands.skipped() - skippedBefore
	beats:Disconnect()
	made.beats = nil

	local stopRates: (() -> ())? = made.stopRates
	if stopRates then
		stopRates()
		made.stopRates = nil
	end

	local steps: RBXScriptConnection? = made.steps
	if steps then
		steps:Disconnect()
		made.steps = nil
	end

	local taken: Taken = {
		sampled = sampled,
		elapsed = elapsed,
		readout = readout,
		totals = totals,
		finishes = finishes,
		roundsDropped = dropped,
		samples = samples,
		rates = rates,
		skipped = skipped,
		walked = walked,
		stuck = stuck,
	}

	local figures: Figures = Figures.figures(taken)
	local controls = Report.settings(shared, settings, timing, #bots, mode)
	Report.save(label, controls, taken, figures, launched, diagnostics)

	for _, line: string in Lines.lines(label, taken) do
		print(line)
	end

	local line: string = summary(samples, timing == Config.smoke)
	return `{label} summary over {second} reads, p50/p95/p99: {line}`, samples, figures
end

return Window
