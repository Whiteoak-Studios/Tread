--[[
    The eight lines a G1 run prints: where it ran and what it timed, the
    calibrations, the island and its starts, the step times by nearest rank,
    the steps left out and the ends inside geometry
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Constants = require(Packages.Tread.Constants)

local Types = require(script.Parent.Parent.Config.Types.G1)

local SKIN: number = Constants.SKIN
local MICROSECONDS: number = 1e6 -- A second's
local P50: number = 0.5
local P95: number = 0.95
local P99: number = 0.99
local WORST: number = 1 -- The share whose nearest rank is the largest sample
local TIME_FIGURE: string = "%.2f" -- Microseconds as the lines print them
local DEPTH_FIGURE: string = "%.4f" -- Studs of depth or gap
local SECONDS_FIGURE: string = "%.1f"
local PLACE_FIGURE: string = "(%.2f, %.2f, %.2f)" -- A corner of the island's box
local NAME: string = "G1Walks" -- How every line starts

type Config = Types.Config
type Context = Types.Context
type Ends = Types.Ends
type Figures = Types.Figures
type Probe = Types.Probe
type Report = Types.Report

local Lines = {}

-- Seconds as the lines print them, in microseconds
local function microseconds(seconds: number): string
	return string.format(TIME_FIGURE, seconds * MICROSECONDS)
end

-- The sample a share of a sorted list is at or under, by nearest rank
local function rank(sorted: { number }, share: number): number
	return sorted[math.max(1, math.ceil(#sorted * share))]
end

-- A list's average and nearest-rank percentiles in microseconds, sorted once in place first
local function spread(samples: { number }): string
	local count: number = #samples
	if count == 0 then
		return "no average or percentiles"
	end

	table.sort(samples)

	local sum: number = 0
	for _, sample: number in samples do
		sum += sample
	end

	local p50: string = microseconds(rank(samples, P50))
	local p95: string = microseconds(rank(samples, P95))
	local p99: string = microseconds(rank(samples, P99))
	local worst: string = microseconds(rank(samples, WORST))

	return `average {microseconds(sum / count)} µs, p50/p95/p99/max {p50}/{p95}/{p99}/{worst} µs`
end

-- A corner of the island's box as the lines print it
local function place(corner: vector): string
	return string.format(PLACE_FIGURE, corner.x, corner.y, corner.z)
end

-- What the first settled start's ground gave the step's rest and the exact overlap query, or that none settled
local function probed(found: Probe?, sink: number): string
	if not found then
		return "no walk started, so the step's rest and the exact overlap query were never asked of terrain"
	end

	local rest: number? = found.rest
	local restClause: string = "the step's rest found no ground under the first start's hull"
	if rest then
		restClause =
			`the step's rest found ground {string.format(DEPTH_FIGURE, found.feet - rest)} studs under its feet`
	end

	local sees: string = found.sees and "sees" or "does not see"

	return `{restClause}, and the exact overlap query, the hull sunk {sink} studs, {sees} terrain`
end

--[[
    The run's eight lines: where it ran and what it timed, the calibration
    before, the island and its starts, the step times, the steps left out,
    the ends inside geometry, the calibration after and how long it took.
    It sorts the samples in place
--]]

function Lines.lines(figures: Figures, context: Context, report: Report): { string }
	local config: Config = context.config
	local where: string = report.studio and "Studio" or "a live server"
	local job: string = report.job ~= "" and report.job or "none"
	local count: number = #figures.samples
	local groundCount: number = #figures.ground
	local steps: Ends = figures.stepEnds
	local walks: Ends = figures.walkEnds

	local server: string = `{where}, place version {report.version}, job {job}, {report.players} real players in`
	local rate: number = context.shared.rates.simulation
	local alone: string = "Step.advance timed alone, one body and no other, on the dev shared table's step settings"
	local casts: string = "engine casts over Workspace.Terrain alone and no water"
	local native: string = "every src/Step module it runs under --!native and the dev rules without it"
	local timed: string = `{alone} and rules at {rate} Hz, {casts}, {native}`
	local program: string = `seed {config.seed}, {config.walks} walks of {config.steps} steps in a row`

	local drawn: string = `{figures.started} walks started from {figures.draws} draws`
	local sea: string = `{figures.sea} under the sea line at {config.sea} studs`
	local unsettled: string = `{figures.unsettled} not on the ground after {config.settle} steps`
	local starts: string =
		`{drawn}, {figures.noGround} found no ground, {sea}, {figures.stuck} stuck at the start, {unsettled}`
	local land: string = `land {place(context.low)} to {place(context.high)}`
	local probe: string = probed(figures.probe, config.sink)
	local island: string = `{NAME} island: {report.cells} terrain cells, {land}; {starts}; {probe}`

	if figures.draws > 0 and figures.noGround == figures.draws then
		local missed: string =
			`every one of the {figures.draws} drop casts found no ground over the {report.cells} cells`
		island = `{island}; {missed}, so the step's sweep, an engine Blockcast, met no terrain anywhere it was cast`
	end

	local ended: string = `{figures.grounded} ending on the ground and {count - figures.grounded} off it`
	local under: string = `{figures.under} with the feet under the sea line`
	local times: string = `{spread(figures.samples)} over {count} steps, {ended}, {under}`
	local grounded: string =
		`over the {groundCount} of them that started and ended on the ground, {spread(figures.ground)}`
	local clause: string = `against G1's {config.lines.average} µs average and {config.lines.p99} µs p99`

	local outside: string = `{figures.outside} began outside the island's box on X or Z`
	local early: string = `{figures.early} walks ended early at a play edge or outside the height range`

	local stepsInside: string = `{steps.overlaps} of {steps.checked} step ends`
	local walksInside: string = `{walks.overlaps} of {walks.checked} walk ends`
	local query: string = `{stepsInside} and {walksInside} by the exact overlap query`
	local deepest: string = string.format(DEPTH_FIGURE, figures.deepest)
	local past: string = `{steps.deep} and {walks.deep} of them past the {SKIN}-stud skin, deepest {deepest} studs`
	local sunk: string = `{steps.sunk} step ends and {walks.sunk} walk ends under the rest height, {past}`

	return {
		`{NAME}: {server}; {timed}; {program}`,
		`{NAME} calibration before: {report.before}`,
		island,
		`{NAME} steps on terrain: {times}; {grounded}; {clause}`,
		`{NAME} steps left out: {outside}; {early}`,
		`{NAME} end positions inside geometry: {query}; {sunk}; {figures.reports} stuck reports from the step`,
		`{NAME} calibration after: {report.after}`,
		`{NAME} finished in {string.format(SECONDS_FIGURE, report.seconds)} s, {report.heartbeats} Heartbeats waited`,
	}
end

return Lines
