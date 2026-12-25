--[[
    G1's types: what a run walks with, gathers and reports, and the functions
    each of its files defines, one part per file, with the table the module
    returns, their join
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local State = require(Packages.Tread.Step.State)

type Collision = State.Collision
type Command = State.Command
type Pressed = State.Pressed
type StepState = State.State
type World = State.World

export type Config = typeof(require(ServerScriptService.Server.Config.G1Walks))
export type Chances = typeof(require(ServerScriptService.Server.Config.G1Walks).chances)

-- Why a start draw gave no walk: no ground under it, ground under the sea line, no clear spot, or still off the ground
export type Refusal = "noGround" | "sea" | "stuck" | "unsettled"

-- What a run walks with, which the scenario builds on the engine and a case over Lune's casts
export type Context = {
	shared: Tread.Shared, -- Its step settings, simulation rate, rules and declarations
	collision: Collision, -- The step's casts over the walks' geometry
	config: Config,
	low: vector, -- The island's box, whose X and Z the starts are drawn inside
	high: vector,
	draws: () -> number, -- From 0 up to but never 1, in the run's fixed order
	clock: () -> number, -- Seconds, which the timer and the slice read
	pause: () -> (), -- Waits, once a slice is spent, before a walk's start
}

-- Ends found inside geometry, a step's or a walk's
export type Ends = {
	checked: number,
	overlaps: number, -- Inside by the exact overlap query
	sunk: number, -- With the feet under the rest height
	deep: number, -- Of those, past the skin
}

-- What the first settled start's ground gave the step's own queries
export type Probe = {
	feet: number, -- Where its feet settled
	rest: number?, -- The rest height the step's rest found under its hull, nil for none
	sees: boolean, -- Whether the exact overlap query found its hull inside when sunk into the ground
}

-- What a run gathered, which it fills as it goes, so a run that stopped still has its walks so far
export type Figures = {
	draws: number, -- Start draws spent
	started: number,
	noGround: number,
	sea: number,
	stuck: number,
	unsettled: number,
	probe: Probe?, -- nil before any start settled
	samples: { number }, -- Seconds each counted step took
	ground: { number }, -- Of those, each that started and ended on the ground
	grounded: number, -- Counted steps that ended on the ground
	under: number, -- Counted steps that ended with the feet under the sea line
	outside: number, -- Steps that began outside the island's box on X or Z, timed and left out
	early: number, -- Walks ended at a play edge or outside the height range
	stepEnds: Ends,
	walkEnds: Ends,
	deepest: number, -- Studs, the most any end sat under the rest height
	reports: number, -- Stuck reports the step gave
}

-- What only the Roblox side knows, which the lines print beside the figures
export type Report = {
	studio: boolean,
	version: number, -- game.PlaceVersion
	job: string, -- game.JobId, empty in Studio
	players: number,
	cells: number, -- Workspace.Terrain's
	before: string, -- The calibration's line before the walks
	after: string, -- And after them
	seconds: number, -- From the first calibration to the last
	heartbeats: number, -- Waited between walks
}

export type Own = {
	figures: () -> Figures,
	command: () -> Command,
	program: (command: Command, draws: () -> number, chances: Chances, last: Pressed) -> (),
	start: (world: World, command: Command, context: Context) -> (StepState?, Refusal?),
	inside: (world: World, state: StepState) -> (boolean, number?),
	run: (context: Context, figures: Figures) -> (),
}

export type Lines = {
	lines: (figures: Figures, context: Context, report: Report) -> { string },
}

export type G1 = {
	figures: index<Own, "figures">,
	command: index<Own, "command">,
	program: index<Own, "program">,
	start: index<Own, "start">,
	inside: index<Own, "inside">,
	run: index<Own, "run">,
	lines: index<Lines, "lines">,
}

return {}
