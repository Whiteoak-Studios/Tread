--[[
    The bot harness's run: what a window takes and gives, what a seeded run
    makes, and the functions each of its files defines, one part per file,
    with the table the module returns, their join
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)
local Volt = require(Packages.Volt)

local Stages = require(Packages.Tread.Server.Stages)
local Tick = require(Packages.Tread.Server.Tick)

local BotTypes = require(ServerScriptService.Server.Bots.Config.Types.Bot)
local Compare = require(ServerScriptService.Server.Bots.Compare)
local Config = require(ServerScriptService.Server.Bots.Config)
local Programs = require(ServerScriptService.Server.Bots.Programs)

type Scenario = Config.Scenario
type Timing = Config.Timing

-- Each figure the window read, a sample a read, by its name
export type Samples = { [string]: { number } }

-- What the window takes of the server beside Tread's stats: each Heartbeat's interval and Stats times, a send rate a read
export type Sampled = {
	frames: { number }, -- Milliseconds
	heartbeatTimes: { number },
	physicsTimes: { number },
	dataSend: { number },
	tickFrames: { number }?, -- A step half's: the milliseconds of each Heartbeat after one a tick began in
}

-- Where a step half's real player stood from its load's point as the window opened, and the studs walked read to read
export type Walked = { from: number, moved: number, last: Vector3 }

-- Verdict memory's running totals as a window last read them: the tests a kept answer settled and the rays a kept box
-- blocked
export type Memory = { kept: number, boxRays: number }

-- Anti-ESP's near hidden rechecks and their gaps summed in seconds, each a running total as a window last read it
export type Near = { checks: number, seconds: number }

-- The stuck reports a window's reads gave, of every body: their sum, the reads so far, the first and last read that
-- held any, 0 before one, and how many held any
export type Stuck = { total: number, reads: number, first: number, last: number, seconds: number }

-- Tread's work each Heartbeat of a window, oldest first, taken from the tick loop's ring as the window reads
export type Readout = {
	times: { number }, -- Seconds of the tick loop's whole work in each, the bots' stage's included
	flags: { number }, -- What the loop did in each, as Tick's flags
	bots: { number }, -- Seconds of the bots' stage in each
	through: number, -- The newest Heartbeat taken, by the loop's count
	gaps: { [number]: boolean }?, -- First retained sample after each gap in the ring
	lost: number, -- Heartbeats the ring no longer held when they came to be taken
}

-- What a window took, which its closing lines and its figures are made from
export type Taken = {
	sampled: Sampled,
	elapsed: number, -- Seconds the window ran
	readout: Readout,
	totals: { number }, -- Each finished tick's summed stages and any finish, in milliseconds
	finishes: { number }, -- Each held tick's finish alone, in milliseconds
	roundsDropped: number, -- The relay's rounds given up past its timeout
	samples: Samples,
	rates: Samples, -- The configured counts over each read's ticks or relay runs
	skipped: number, -- Commands lazy decode passed over unread
	walked: Walked?, -- A step half's real player, nil for every other load and with no real player in
	stuck: Stuck,
}

-- What watches a run's window beside the stats, started after the warm-up's read and stopped after the window
export type Probe = {
	start: (entries: { any }) -> (), -- With the fleet's entries
	stop: (samples: Samples) -> string, -- Gives its line, from every figure the window read
}

-- An NPC a run built, with its own command and program
export type Driven = {
	npc: Tread.Npc,
	group: string,
	first: Vector3, -- Where it stood once built
	awake: boolean,
	steer: Programs.Steer?, -- nil for one left standing
	command: Tread.Command, -- Its own, which its program refills each tick
}

-- A sleeper a run laid
export type Laid = {
	sleeper: Tread.Sleeper,
	group: string,
}

-- What one seeded run made, all of which it removes whatever happened
export type Made = {
	floors: Folder?,
	groups: { [Volt.Bot]: string }, -- Each of its bots' group
	bots: { [Volt.Bot]: BotTypes.Bot }, -- Each of its bots' client side
	npcs: { Driven },
	sleepers: { Laid },
	reports: { [string]: { [string]: number } }, -- Its bots' reports by group and kind
	stopReports: (() -> ())?,
	stopDiagnostics: (() -> ())?, -- Unhook the optional observation pass if the window throws
	stopDriver: (() -> ())?, -- Takes the NPCs' driver off the bots' stage
	stopRates: (() -> ())?, -- Stops the relay's per-run measurements
	beats: RBXScriptConnection?, -- The window's Heartbeat samples while it runs
	steps: RBXScriptConnection?, -- A step half's read of the tick loop's count before each Heartbeat, while it runs
	probing: Probe?, -- The probe while it is started and not yet stopped
	viewers: { Player }, -- The real players it set a render distance for, put back after
}

export type Own = {
	run: (name: string, timing: Timing, probe: Probe?, distance: number?, serial: boolean?) -> (boolean, string),
	runWorkers: (
		name: string,
		timing: Timing,
		workers: boolean,
		probe: Probe?,
		half: string?
	) -> (boolean, string, Compare.Figures?),
}

export type Setup = {
	workers: () -> number,
	offset: (scenario: Scenario, fixed: boolean) -> Vector3,
	modeLine: (
		label: string,
		started: number,
		asked: boolean?,
		inProcess: number,
		views: { number },
		split: boolean,
		clocks: boolean
	) -> string,
	mode: (label: string, asked: boolean) -> string,
	missed: (asked: boolean, started: number, inProcess: number, real: number) -> string?,
}

export type Rings = {
	settled: () -> number,
	tickTotals: (stages: { Tick.Stage }, count: number, finishes: Tick.Ring?, through: number?) -> { number },
	finishTimes: (finishes: Tick.Ring, after: number, through: number) -> { number },
	takeBeats: (readout: Readout, beats: Tick.Heartbeats, bots: Tick.Stage?) -> (),
	pooled: (readout: Readout) -> { number },
	places: (flags: { number }) -> { number },
	ticked: (beats: Tick.Heartbeats, count: number) -> boolean,
	rounds: (flags: { number }) -> (number, number),
	deferrals: (flags: { number }) -> (number, number),
}

export type Reads = {
	counts: (stats: { [string]: any }, samples: Samples, previous: Stages.Counts?, current: Stages.Counts?) -> (),
	memory: (last: Memory, kept: number, boxRays: number, ticks: any, rates: Samples) -> (),
	near: (last: Near, checks: number, seconds: number, readSeconds: any, rates: Samples) -> (),
	clocks: (stats: { [string]: any }, samples: Samples) -> (),
	upstream: (
		seen: { [any]: number },
		players: { any },
		bots: { any },
		bytesIn: (key: any) -> number,
		stats: { [string]: any }?,
		samples: Samples
	) -> (),
	stuck: (stuck: Stuck, reports: any) -> (),
}

export type Lines = {
	runName: (name: string, distance: number?, workers: boolean?, half: string?) -> string,
	calibrated: (line: string) -> number?,
	recovery: (kind: string, recovery: BotTypes.Recovery, rate: number) -> string,
	clocksLine: (label: string, samples: Samples) -> string?,
	g4Line: (label: string, taken: Taken) -> string,
	lines: (label: string, taken: Taken) -> { string },
}

export type Figures = {
	figures: (taken: Taken) -> Compare.Figures,
}

export type Run = {
	run: index<Own, "run">,
	runWorkers: index<Own, "runWorkers">,
	workers: index<Setup, "workers">,
	offset: index<Setup, "offset">,
	modeLine: index<Setup, "modeLine">,
	mode: index<Setup, "mode">,
	missed: index<Setup, "missed">,
	settled: index<Rings, "settled">,
	tickTotals: index<Rings, "tickTotals">,
	finishTimes: index<Rings, "finishTimes">,
	takeBeats: index<Rings, "takeBeats">,
	pooled: index<Rings, "pooled">,
	places: index<Rings, "places">,
	ticked: index<Rings, "ticked">,
	rounds: index<Rings, "rounds">,
	deferrals: index<Rings, "deferrals">,
	counts: index<Reads, "counts">,
	memory: index<Reads, "memory">,
	near: index<Reads, "near">,
	clocks: index<Reads, "clocks">,
	upstream: index<Reads, "upstream">,
	stuck: index<Reads, "stuck">,
	runName: index<Lines, "runName">,
	calibrated: index<Lines, "calibrated">,
	recovery: index<Lines, "recovery">,
	clocksLine: index<Lines, "clocksLine">,
	g4Line: index<Lines, "g4Line">,
	lines: index<Lines, "lines">,
	figures: index<Figures, "figures">,
}

return {}
