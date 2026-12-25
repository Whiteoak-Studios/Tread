--[[
    A run's text: its name in its lines, the loop its calibration line
    gives, a group line's figure for a kind of fault's ends, and the lines
    its window prints as it closes
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Relay = require(Packages.Tread.Server.Relay)

local BotTypes = require(ServerScriptService.Server.Bots.Config.Types.Bot)
local Common = require(script.Parent.Common)
local Frames = require(ReplicatedStorage.Shared.Dev.Frames)
local Lists = require(script.Parent.Lists)
local Rings = require(script.Parent.Rings)
local Types = require(ServerScriptService.Server.Bots.Config.Types.Run)

local FPS: number = require(ServerScriptService.Server.Bots.Config).fps
local TICK_STAGES: { string } = require(ServerScriptService.Server.Bots.Config).tick.stages
local BESIDE: string = require(ServerScriptService.Server.Bots.Config).tick.beside
local COUNTS: { string } = require(ServerScriptService.Server.Bots.Config).tick.counts
local RELAY_COUNTS: { string } = require(ServerScriptService.Server.Bots.Config).tick.relayCounts
local BY_HEARTBEAT: { number } = require(ServerScriptService.Server.Bots.Config).tick.byHeartbeat
local MILLISECONDS: number = Frames.MILLISECONDS -- A second's, which stage times print in
local PERCENT: number = 100 -- Turns a share into the number a pNN label shows
local P50: number = 0.5
local P95: number = 0.95
local LARGEST: number = 1 -- The share whose nearest rank is a list's largest
local UPSTREAM: { number } = { P50, P95, LARGEST } -- The shares the upstream prints at
local FIGURE: string = "%.3f" -- Each stats figure and stage time as the summaries print it
local RAW: string = "%.4g" -- Four significant digits, for frame times and Stats' figures, whose units differ
local SEPARATOR: string = "; " -- Between the parts of one line
local SUM: string = " + " -- Between the summed stages' names
local FINISH: string = "finish" -- What the lines call the relay's finish, which a held tick's sum takes
local STUDS: string = "%.2f" -- A distance as the real player's line prints it
local LOOP: string = "^native loop .-p50/p95 ([%d%.]+)/" -- The calibration line's native loop p50, its first figure
local PLACES: { string } = Common.PLACES

type Readout = Types.Readout
type Sampled = Types.Sampled
type Samples = Types.Samples
type Stuck = Types.Stuck
type Taken = Types.Taken
type Walked = Types.Walked

local Lines = {}

--[[
    What a run's lines call it: the scenario's name, marked with any render
    distance, then with the step benchmark's half when one is given and the
    relay mode it asked for otherwise, in one word, so the report still drops
    its per-second lines
--]]

function Lines.runName(name: string, distance: number?, workers: boolean?, half: string?): string
	local run: string = name
	if distance then
		run = `{name}@{distance}`
	end

	if half then
		run = `{run}/{half}`
	elseif workers == true then
		run = `{run}/workers`
	elseif workers == false then
		run = `{run}/serial`
	end

	return run
end

-- The native loop's p50 a calibration line gives first, nil for a line that gives none
function Lines.calibrated(line: string): number?
	local matched: string? = string.match(line, LOOP)

	return matched and tonumber(matched)
end

--[[
    The server's line over the window, as the A0 arm's: Heartbeats a
    second, each one's interval as its frame time and its low share as the
    server's frame rate, and Stats' figures raw, since their units are
    unproven
--]]

local function serverLine(label: string, sampled: Sampled, elapsed: number): string
	local rates: { number } = {}
	for _, frame: number in sampled.frames do
		table.insert(rates, MILLISECONDS / frame)
	end

	local parts: { string } = {
		`{label} server: {string.format(RAW, #sampled.frames / elapsed)} Heartbeats a second`,
		`frame ms p50/p95/p99 {Lists.spread(sampled.frames, RAW)}`,
		`server FPS p{math.round(FPS * PERCENT)} {string.format(RAW, Frames.percentile(rates, FPS))}`,
		`Stats.HeartbeatTime p50/p95/p99 {Lists.spread(sampled.heartbeatTimes, RAW)}`,
		`Stats.PhysicsStepTime p50/p95/p99 {Lists.spread(sampled.physicsTimes, RAW)}`,
		`Stats.DataSendKbps p50/p95/p99 {Lists.spread(sampled.dataSend, RAW)}`,
	}

	return table.concat(parts, SEPARATOR)
end

--[[
    The tick stages' line: their total a tick over the window with each
    held tick's finish, the stage beside them's p95 as each read gave it,
    the finish alone over the held ticks, and the rounds the relay gave up
--]]

local function tickLine(
	label: string,
	totals: { number },
	samples: Samples,
	finishes: { number },
	dropped: number
): string
	local besideKey: string = `{BESIDE}P95Ms`
	local summed: string = `{table.concat(TICK_STAGES, SUM)}{SUM}{FINISH}`
	local parts: { string } = {
		`{label} Tread tick stages a tick, {summed}, ms p50/p95/p99 {Lists.spread(totals, FIGURE)}`,
		`{#totals} ticks`,
		`{BESIDE} p95 ms beside them, p50/p95/p99 over the reads {Lists.spread(samples[besideKey] or {}, FIGURE)}`,
		`the {FINISH} alone ms p50/p95/p99 {Lists.spread(finishes, FIGURE)} over {#finishes} held ticks`,
		`{dropped} rounds dropped`,
	}

	return table.concat(parts, SEPARATOR)
end

--[[
    Tread's time a Heartbeat by its place in the tick at the configured
    shares, less the bots' stage, which shows apart, with the Heartbeats in
    each place, the relay's rounds in by the next Heartbeat and later, and
    the Heartbeats the ring lost before the window took them
--]]

local function heartbeatLine(label: string, readout: Readout): string
	local tread: { { number } }, bots: { { number } } = Lists.byPlace(readout)

	local parts: { string } = {}
	for place: number, name: string in PLACES do
		local own: string = Lists.spread(tread[place], FIGURE, BY_HEARTBEAT)
		local stage: string = Lists.spread(bots[place], FIGURE, BY_HEARTBEAT)
		table.insert(parts, `{name} {own} with the bots' stage {stage} over {#tread[place]}`)
	end

	local inTime: number, late: number = Rings.rounds(readout.flags)
	local head: string =
		`{label} Tread ms a Heartbeat by its place in the tick, {Lists.labels(BY_HEARTBEAT)}, less the bots' stage`
	local rounds: string = `{inTime} rounds in by the next Heartbeat, {late} later`
	local lost: string = `{readout.lost} Heartbeats not read`

	return `{head}: {table.concat(parts, SEPARATOR)}{SEPARATOR}{rounds}{SEPARATOR}{lost}`
end

--[[
    Tread's time a Heartbeat less the bots' stage over every Heartbeat the
    window took, those before its first tick included, at the configured
    shares, with the ticks the split deferred and its fallbacks
--]]

local function pooledLine(label: string, readout: Readout): string
	local times: { number } = Rings.pooled(readout)
	local deferred: number, fallbacks: number = Rings.deferrals(readout.flags)
	local head: string = `{label} Tread ms a Heartbeat over every Heartbeat, less the bots' stage`
	local split: string = `{deferred} ticks deferred, {fallbacks} fallbacks`

	local cost: Lists.Cost = Lists.cost(times, readout.gaps)
	local mean: string = string.format(FIGURE, cost.mean)
	local maximum: string = string.format(FIGURE, cost.maximum)
	local detail: string = `mean/max ms {mean}/{maximum}, {cost.over} past 1/60 s, longest {cost.longest}`
	if #times == 0 then
		detail = "no frames sampled"
	end

	if readout.lost > 0 then
		detail = `incomplete ({readout.lost} lost), retained only: {detail}`
	end

	local pooled: string = `{head}, p50/p95/p99 {Lists.spread(times, FIGURE)} over {#times} Heartbeats`
	return `{pooled}{SEPARATOR}{split}{SEPARATOR}{detail}`
end

-- The configured counts over the window, each read's change a relay run for a relay count and a tick for the rest
local function countsLine(label: string, rates: Samples): string
	local parts: { string } = {}
	for _, name: string in COUNTS do
		local over: string = table.find(RELAY_COUNTS, name) and "relay run" or "tick"
		table.insert(parts, `{name} a {over} {Lists.spread(rates[name] or {}, FIGURE)}`)
	end

	return `{label} counts, p50/p95/p99 over the reads: {table.concat(parts, SEPARATOR)}`
end

--[[
    A group line's figure for one kind of fault's ends: how many its bots
    saw, after how many each body stepped on its bot's own command, and the
    most ticks from an end to that step, beside 1 s in ticks at the rate
--]]

function Lines.recovery(kind: string, recovery: BotTypes.Recovery, rate: number): string
	local slowest: string = `the slowest back on its own command {recovery.worst} ticks after its end`

	return `{recovery.ended} {kind} ends, {recovery.recovered} recovered, {slowest}, 1 s being {rate} ticks`
end

--[[
    The relay clocks' line over the window, each section's newest run at
    the configured shares over the reads, in the relay's own order, with
    the two measured across a worker's clock and the main thread's last.
    Nil when no read carried the clocks
--]]

function Lines.clocksLine(label: string, samples: Samples): string?
	local parts: { string } = {}
	for _, name: string in Relay.CLOCKS do
		local times: { number }? = samples[`clock {name}Ms`]
		if times then
			table.insert(parts, `{name} {Lists.spread(times, FIGURE)}`)
		end
	end

	if #parts == 0 then
		return nil
	end

	local head: string = `{label} relay clocks, ms p50/p95/p99 over the reads`
	local across: string = "delivery and back across a worker's clock and the main thread's"

	return `{head}, {across}: {table.concat(parts, SEPARATOR)}`
end

--[[
    G4's line over the window: the totals, never percentiles, of the records
    the relay cut, floors and fills together, so an upper bound on floor
    violations exact at 0, the viewer turns it left, the relay ticks it
    skipped, its far halvings and the rounds dropped, then the upstream at
    p50, p95 and largest, and the stuck reports with the reads that held any
--]]

function Lines.g4Line(label: string, taken: Taken): string
	local samples: Samples = taken.samples
	local cut: number = Lists.sum(samples.recordsCut)
	local records: string = `{cut} records cut over the window, floors and fills together`
	local bound: string = `{records}, so at most {cut} floor violations`
	local left: string = `{Lists.sum(samples.relayLeft)} viewer turns the relay left`
	local skipped: string = `{Lists.sum(samples.relaySkipped)} relay ticks skipped`
	local caps: string =
		`{left}, {skipped}, {Lists.sum(samples.farHalved)} far halvings, {taken.roundsDropped} rounds dropped`
	local players: string = `real players {Lists.spread(samples.upstreamBytes or {}, FIGURE, UPSTREAM)}`
	local bots: string = `the largest bot each read {Lists.spread(samples.botUpstreamBytes or {}, FIGURE, UPSTREAM)}`
	local upstream: string = `upstream B a second p50/p95/largest, {players}, {bots}`

	-- A group line counts only its bots' reports, so this sum can pass a load's group totals
	local stuck: Stuck = taken.stuck
	local held: string = ""
	if stuck.seconds > 0 then
		held = ` in {stuck.seconds} seconds, the first second {stuck.first} and the last {stuck.last}`
	end

	local whose: string = "stuck reports of every body, real players and NPCs too"
	local reports: string = `{whose}, where a group line counts its bots' alone: {stuck.total} over the window{held}`
	local parts: string = table.concat({ bound, caps, upstream, reports }, SEPARATOR)

	return `{label} floors, upstream and stuck: {parts}`
end

--[[
    The lines a window prints as it closes, in order: the server's, Tread's
    time a Heartbeat by its place in the tick and over every Heartbeat, the
    tick stages', the counts', G4's, a step half's real player's while it
    had one and, while any read carried them, the relay clocks'
--]]

function Lines.lines(label: string, taken: Taken): { string }
	local lines: { string } = {
		serverLine(label, taken.sampled, taken.elapsed),
		heartbeatLine(label, taken.readout),
		pooledLine(label, taken.readout),
		tickLine(label, taken.totals, taken.samples, taken.finishes, taken.roundsDropped),
		countsLine(label, taken.rates),
		Lines.g4Line(label, taken),
	}

	local walked: Walked? = taken.walked
	if walked then
		local from: string = `{string.format(STUDS, walked.from)} studs from the load's point as the window opened`
		table.insert(lines, `{label} real player: {from}, {string.format(STUDS, walked.moved)} walked in it`)
	end

	local clocks: string? = Lines.clocksLine(label, taken.samples)
	if clocks then
		table.insert(lines, clocks)
	end

	return lines
end

return Lines
