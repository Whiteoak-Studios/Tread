--[[
    The bot panel's numbers over one window: the server's frames and tick
    stages read from their rings, and the lines the panel shows them and
    the split's state in
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Tick = require(Packages.Tread.Server.Tick)

local Frames = require(ReplicatedStorage.Shared.Dev.Frames)
local Run = require(ServerScriptService.Server.Bots.Run)
local Types = require(ServerScriptService.Server.Config.Types.BotPanel)

local MEDIAN: number = require(ServerScriptService.Server.Config.BotPanel).median
local HIGH: number = require(ServerScriptService.Server.Config.BotPanel).high
local TICK_STAGES: { string } = require(ServerScriptService.Server.Bots.Config).tick.stages
local BESIDE: string = require(ServerScriptService.Server.Bots.Config).tick.beside
local BOTS_STAGE: string = require(ServerScriptService.Server.Bots.Config).stage

local MILLISECONDS: number = Frames.MILLISECONDS -- A second's, which every time shows in
local PERCENT: number = 100 -- Turns a share into the number a pNN label shows
local FIGURE: string = "%.3f" -- Each time as the panel shows it
local RATE: string = "%.1f" -- The Heartbeats a second
local SHARE: string = "%.1f" -- The share of the ticks deferred, in percent
local SEPARATOR: string = ", " -- Between the stages of one line
local VIEWS: string = "/" -- Between the workers' view counts
local NEWLINE: string = "\n"
local FINISH: string = "finish" -- What the panel calls the relay's finish, which a held tick's total takes

-- What the panel shows beside the tick stages, the stages whose times never join their total and the finish
local SHOWN_BESIDE: { string } = { BESIDE, BOTS_STAGE, FINISH }

type Finished = Types.Finished
type Read = Types.Read

local Window = {}

-- A ring's times since its head stood at head, in seconds, no more than the ring holds
local function since(ring: { times: { number }, held: number, head: number }, head: number): { number }
	local capacity: number = #ring.times
	local runs: number = math.min((ring.head - head) % capacity, ring.held)
	local times: { number } = {}

	for back: number = runs, 1, -1 do
		table.insert(times, ring.times[(ring.head - back) % capacity + 1])
	end

	return times
end

--[[
    The server's numbers over one window: its Heartbeats a second and its
    frame times' middle and high end, the tick stages' sums over the ticks
    it ran, each held one's finish among them given finished, and each
    shown stage's high end over its own runs since its ring's head stood
    where heads has it, 0 for a stage added since, and the finish's beside
    them given finished. It sorts frames in place
--]]

function Window.read(
	frames: { number },
	elapsed: number,
	stages: { Tick.Stage },
	heads: { [string]: number },
	ticks: number,
	finished: Finished?
): Read
	local ring: Tick.Ring? = nil
	local through: number? = nil
	if finished then
		ring = finished.ring
		through = finished.through
	end

	local totals: { number } = {}
	for _, total: number in Run.tickTotals(stages, ticks, ring, through) do
		table.insert(totals, total * MILLISECONDS)
	end

	local highs: { [string]: number } = {}
	for _, stage: Tick.Stage in stages do
		if table.find(TICK_STAGES, stage.name) or table.find(SHOWN_BESIDE, stage.name) then
			highs[stage.name] = Frames.percentile(since(stage, heads[stage.name] or 0), HIGH) * MILLISECONDS
		end
	end

	if finished then
		highs[FINISH] = Frames.percentile(since(finished.ring, finished.head), HIGH) * MILLISECONDS
	end

	return {
		rate = #frames / elapsed,
		frameMedian = Frames.percentile(frames, MEDIAN),
		frameHigh = Frames.percentile(frames, HIGH),
		ticks = ticks,
		totalMedian = Frames.percentile(totals, MEDIAN),
		totalHigh = Frames.percentile(totals, HIGH),
		stages = highs,
	}
end

local function figure(time: number): string
	return string.format(FIGURE, time)
end

-- Each named stage's high end in one line, the stages the tick lacks left out
local function times(read: Read, names: { string }): string
	local parts: { string } = {}
	for _, name: string in names do
		local time: number? = read.stages[name]
		if time then
			table.insert(parts, `{name} {figure(time)}`)
		end
	end

	return table.concat(parts, SEPARATOR)
end

--[[
    The numbers as the panel shows them, a line each: the frames, the
    Heartbeat's own work, the tick stages' total, each stage's high end,
    and the real players and bots on the server

    @ heartbeatTime | Stats.HeartbeatTime in milliseconds
--]]

function Window.describe(read: Read, heartbeatTime: number, real: number, bots: number): string
	local median: string = `p{math.round(MEDIAN * PERCENT)}`
	local high: string = `p{math.round(HIGH * PERCENT)}`
	local frames: string = `frame ms {median} {figure(read.frameMedian)} {high} {figure(read.frameHigh)}`
	local total: string = `tick stages a tick ms {median} {figure(read.totalMedian)} {high} {figure(read.totalHigh)}`

	local lines: { string } = {
		`{string.format(RATE, read.rate)} Heartbeats a second, {frames}`,
		`Stats.HeartbeatTime {figure(heartbeatTime)} ms`,
		`{read.ticks} ticks, {total}`,
		`{high} ms: {times(read, TICK_STAGES)}`,
		`Beside them, {high} ms: {times(read, SHOWN_BESIDE)}`,
		`{real} real players, {bots} bots`,
	}

	return table.concat(lines, NEWLINE)
end

--[[
    The split's line under the numbers: whether the tick loop has it on,
    how many of the read's ticks deferred, one a Heartbeat flagged DEFERRED,
    the send term the history adds in milliseconds, and the views the relay
    holds in process and on each worker, the panel's bots' among them

    @ sendLag | History.sendLagSeconds, in seconds
--]]

function Window.splitLine(
	on: boolean,
	flags: { number },
	ticks: number,
	sendLag: number,
	inProcess: number,
	views: { number }
): string
	local deferred: number = 0
	for _, flag: number in flags do
		if bit32.btest(flag, Tick.DEFERRED) then
			deferred += 1
		end
	end

	local share: number = ticks > 0 and deferred / ticks * PERCENT or 0
	local state: string = on and "on" or "off"
	local ticked: string = `{deferred} of {ticks} ticks deferred, {string.format(SHARE, share)}%`

	local homes: string = `views {inProcess} in process`
	if #views > 0 then
		homes = `{homes}, {table.concat(views, VIEWS)} on the workers`
	end

	return `Split {state}: {ticked}; send term {figure(sendLag * MILLISECONDS)} ms; {homes}`
end

return Window
