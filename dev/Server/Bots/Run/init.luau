--[[
    One of the bot harness's scenarios on the dev game's server, seed by
    seed after any calibration: bodies laid out at any render distance and
    relay mode, a warm-up, a window of Tread's stats and frames, all undone
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Merge = require(Packages.Tread.Functions.Merge)

local Calibration = require(ServerScriptService.Server.Calibration)
local Compare = require(ServerScriptService.Server.Bots.Compare)
local Config = require(ServerScriptService.Server.Bots.Config)
local Figures = require(script.Figures)
local Lines = require(script.Lines)
local Reads = require(script.Reads)
local Rings = require(script.Rings)
local Seed = require(script.Seed)
local Setup = require(script.Setup)
local Types = require(ServerScriptService.Server.Bots.Config.Types.Run)

local SCENARIOS: { [string]: Config.Scenario } = require(ServerScriptService.Server.Bots.Config.Scenarios)
local SEPARATOR: string = "; " -- Between the parts of one line

type Figures = Compare.Figures
type Scenario = Config.Scenario
type Timing = Config.Timing

-- The types callers name through the run, which its types file holds
export type Readout = Types.Readout
export type Probe = Types.Probe

local Run = {}

--[[
    A scenario's seeds in turn after the server's speed calibration, with
    its probe, render distance, the relay mode its name is marked with, nil
    leaving it unmarked, any step benchmark half, which stands on the fixed
    ground, and whether its bots' views go on the relay's workers, and
    whether every run drove and cleaned up, with a line for each, and the
    figures the last seed's lines carry, the calibration's loop beside them
--]]

local function runAll(
	name: string,
	timing: Timing,
	probe: Probe?,
	distance: number?,
	workers: boolean?,
	half: string?,
	asked: boolean
): (boolean, string, Figures?)
	local scenario: Scenario? = SCENARIOS[name]
	if not scenario then
		return false, `Bots {name}: no scenario has that name`, nil
	end

	local run: string = Lines.runName(name, distance, workers, half)

	-- Before the first load, so it times nothing a load does
	local calibrated: boolean, calibration: string = Calibration.run()
	if not calibrated then
		return false, `Bots {run}: {calibration}`, nil
	end

	print(`Bots {run} calibration: {calibration}`)

	local loop: number? = Lines.calibrated(calibration)
	local passed: boolean = true
	local lines: { string } = {}
	local figures: Figures? = nil

	for _, seed: number in timing.seeds do
		local ok: boolean, line: string, carried: Figures? =
			Seed.runSeed(run, scenario, seed, timing, probe, distance, asked, half ~= nil)
		passed = passed and ok
		table.insert(lines, line)

		if carried and loop then
			carried.calibration = loop
		end

		figures = carried
	end

	return passed, table.concat(lines, SEPARATOR), figures
end

--[[
    Runs a scenario for each of the timing's seeds in turn, after the
    server's speed calibration, a probe beside each window and every viewer
    at a render distance when given, its bots' views on the relay's workers
    when the server started some and in process when serial is true, its
    name unmarked either way, and gives whether every run drove and cleaned
    up, with a line for each. Every read, summary and probe's line prints
    as it comes
--]]

function Run.run(name: string, timing: Timing, probe: Probe?, distance: number?, serial: boolean?): (boolean, string)
	local passed: boolean, line: string = runAll(name, timing, probe, distance, nil, nil, serial ~= true)

	return passed, line
end

--[[
    Runs a scenario as Run.run does, with its bots' views on the relay's
    workers when workers is true and the server started some, and in
    process otherwise, its name marked with the step benchmark's half when
    one is given, which stands on the plaza's spawn, and with the mode it
    asked for otherwise. It gives the figures its last seed's lines carry
    too, nil when no window ran
--]]

function Run.runWorkers(
	name: string,
	timing: Timing,
	workers: boolean,
	probe: Probe?,
	half: string?
): (boolean, string, Figures?)
	return runAll(name, timing, probe, nil, workers, half, workers)
end

-- Every function a part lists is defined with its signature, and every function a file defines is listed
local _: Types.Own, _: Types.Setup, _: Types.Rings, _: Types.Reads, _: Types.Lines, _: Types.Figures =
	Run, Setup, Rings, Reads, Lines, Figures
local _: typeof(Run), _: typeof(Setup), _: typeof(Rings), _: typeof(Reads), _: typeof(Lines), _: typeof(Figures) =
	Run :: Types.Own,
	Setup :: Types.Setup,
	Rings :: Types.Rings,
	Reads :: Types.Reads,
	Lines :: Types.Lines,
	Figures :: Types.Figures

-- Each sibling's functions join the module's table, and a name defined twice stops the load
Merge(Run, { Setup, Rings, Reads, Lines, Figures }, "Run")

return Run :: Types.Run
