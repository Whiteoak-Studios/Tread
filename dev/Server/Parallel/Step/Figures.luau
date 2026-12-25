--[[
    ParallelStep's figures: what each probe gives the judge, a probe that
    never ran left out, and the load attributes P9 reads in the order a
    step worker sets them
--]]

--!strict
local ServerScriptService = game:GetService("ServerScriptService")

local Builtins = require(ServerScriptService.Server.Parallel.Builtins)
local Queries = require(ServerScriptService.Server.Parallel.Queries)
local Work = require(ServerScriptService.Server.Parallel.Work)

-- A step worker's loads in the order it runs them, each attribute true or its failure's message
local LOADS: { string } =
	{ Work.CONFIG, Work.ENGINE, Work.WORLD, Work.BUILTINS, Work.QUERIES, Work.CASTS, Work.WORLD_BUILT }

type Tally = Queries.Tally
type OverlapTally = Queries.OverlapTally
type Result = Builtins.Result

-- P9's check as one clone answered it
export type Check = {
	same: boolean, -- Whether its own include list held the main thread's instances in their order
	own: number, -- Entries in its own list
	received: number, -- Entries in the list it was sent
}

-- P9: each clone's load attributes as read, and its answer to the check or the error it gave, by its index
export type Loads = {
	loads: { [number]: { [string]: unknown } },
	checks: { [number]: Check },
	failures: { [number]: string },
}

-- One clone's P2 answer, its results compared with the main thread's
export type Cast = {
	hash: number, -- Its plan's
	seconds: number, -- Its cast's, by its own os.clock()
	tallies: { Tally }, -- The main thread's results against its, a kind each in Layout.KINDS order
}

-- P2: the main thread's plan, cast and results, and each clone's answer or error by its index
export type Casts = {
	slots: number,
	parts: number, -- BaseParts under the test content, which a hit's index counts in
	hash: number, -- The main thread's plan's
	seconds: number, -- Its cast's
	tallies: { Tally }, -- Its results against themselves, so only their hits count
	casts: { [number]: Cast },
	failures: { [number]: string },
}

-- One of P7's arms: each clone's answers against the main thread's, or its error, by its index
export type Arm = {
	name: string,
	tallies: { [number]: OverlapTally },
	failures: { [number]: string },
}

-- P7: the main thread's boxes and those it found overlapping, and each arm in the order they ran
export type Overlaps = {
	boxes: number,
	overlapping: number,
	arms: { Arm },
}

-- P3: the main thread's battery, and each clone's or its error by its index
export type Battery = {
	main: Result,
	results: { [number]: Result },
	failures: { [number]: string },
}

-- Every probe's figures, a probe that never ran left out
export type Figures = {
	workers: number,
	wait: number, -- Seconds each probe's answers had
	loads: Loads?,
	casts: Casts?,
	overlaps: Overlaps?,
	battery: Battery?,
	stopped: string?, -- Why the run stopped short
}

local Figures = {
	LOADS = LOADS,
}

return Figures
