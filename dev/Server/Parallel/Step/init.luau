--[[
    ParallelStep's probes on clones of the step worker: P9's loads, P2's
    casts, P7's overlaps and P3's battery, each clone's answers compared
    with the main thread's, and the judge giving their lines and problems
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Engine = require(ReplicatedStorage.Packages.Tread.Step.Engine)
local Shared = require(ReplicatedStorage.Shared.Dev.Config)
local State = require(ReplicatedStorage.Packages.Tread.Step.State)

local Figures = require(script.Figures)
local Judges = require(script.Judges)
local Pool = require(ServerScriptService.Server.Parallel.Pool)
local Probes = require(script.Probes)

-- The Actor every step worker is cloned from, which never works itself
local Template = ServerScriptService.Server.Parallel.StepWorker

local WORKERS: number = require(ServerScriptService.Server.Config.Parallel).step.workers
local ANSWER_WAIT: number = require(ServerScriptService.Server.Config.Parallel).step.answerWait

type Collision = State.Collision
type Loads = Figures.Loads
type Casts = Figures.Casts
type Overlaps = Figures.Overlaps
type Battery = Figures.Battery
type Figures = Figures.Figures

local Step = {}

--[[
    The probes' figures turned into a line a probe a clone, with the main
    thread's own line first in each, and every problem found, each naming
    its probe, its clone and what differed. Times are printed and never
    judged, and a probe that never ran is a problem of its own
--]]

function Step.judge(figures: Figures): ({ string }, { string })
	local lines: { string } = {}
	local problems: { string } = {}

	local stopped: string? = figures.stopped
	if stopped then
		table.insert(problems, `stopped short: {stopped}`)
	end

	local loads: Loads? = figures.loads
	if loads then
		Judges.loads(figures, loads, lines, problems)
	else
		table.insert(problems, "P9 did not run")
	end

	local casts: Casts? = figures.casts
	if casts then
		Judges.casts(figures, casts, lines, problems)
	else
		table.insert(problems, "P2 did not run")
	end

	local overlaps: Overlaps? = figures.overlaps
	if overlaps then
		Judges.overlaps(figures, overlaps, lines, problems)
	else
		table.insert(problems, "P7 did not run")
	end

	local battery: Battery? = figures.battery
	if battery then
		Judges.battery(figures, battery, lines, problems)
	else
		table.insert(problems, "P3 did not run")
	end

	return lines, problems
end

--[[
    Runs the four probes on WORKERS clones of the step worker, its own casts
    built from the dev shared table and destroyed after, then judges them.
    The pool takes the clones and their events away whatever happened
--]]

function Step.run(): ({ string }, { string })
	local figures: Figures = { workers = WORKERS, wait = ANSWER_WAIT }

	figures.stopped = Pool.with(WORKERS, function (actors: { Actor }): string?
		local casts: Collision = Engine.casts(Shared.collision)
		local ran: boolean, thrown: unknown = pcall(Probes.run, actors, casts, figures)
		casts.destroy()

		if not ran then
			error(thrown, 0)
		end

		return nil
	end, Template)

	return Step.judge(figures)
end

return Step
