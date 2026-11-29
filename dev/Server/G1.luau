--[[
    G1's walks on the build's real step: seeded starts dropped onto the
    island, each step's program of presses, Step.advance timed alone, the
    end-position checks after each step, and the lines the run prints
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Collide = require(Packages.Tread.Step.Collide)
local Constants = require(Packages.Tread.Constants)
local Hulls = require(Packages.Tread.Step.Hulls)
local Math = require(Packages.Tread.Step.Math)
local State = require(Packages.Tread.Step.State)
local Step = require(Packages.Tread.Step)
local World = require(Packages.Tread.Step.World)

local SKIN: number = Constants.SKIN
local PLAY_BOUND: number = Constants.PLAY_BOUND
local HEIGHT_MIN: number = Constants.HEIGHT_MIN
local HEIGHT_MAX: number = Constants.HEIGHT_MAX
local TURN: number = 2 * math.pi -- Radians a heading is drawn over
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

type Command = State.Command
type Collision = State.Collision
type Hit = State.Hit
type Pressed = State.Pressed
type Settings = State.Settings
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
	early: number, -- Walks ended past the wire's bounds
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

local G1 = {}

local function newEnds(): Ends
	return { checked = 0, overlaps = 0, sunk = 0, deep = 0 }
end

-- A list of game values filled from the shared table's declarations, each with its start
local function fill(into: State.Values, fields: { State.Field })
	for _, field: State.Field in fields do
		local start: (number | boolean)? = field.start
		if start == nil then
			error(`The shared table's field {field.name} gives no start for a walk's body to begin from`, 0)
		end

		into[field.name] = start
	end
end

-- A body's hull box where its feet stand, its center first
local function hull(world: World, state: StepState): (vector, vector)
	local settings: Settings = world.settings
	local height: number = Hulls.height(state, settings)
	local width: number = settings.radius + settings.radius
	local feet: vector = state.position

	return vector.create(feet.x, feet.y + height / 2, feet.z), vector.create(width, height, width)
end

-- What the step's rest and the exact overlap query give at the first settled start, its hull sunk for the second
local function probe(world: World, state: StepState, sink: number): Probe
	local center: vector, size: vector = hull(world, state)
	local sunk: vector = vector.create(center.x, center.y - sink, center.z)

	return {
		feet = state.position.y,
		rest = world.collision.rest(center, size),
		sees = world.collision.overlap(sunk, size),
	}
end

-- Counts an end the checks found, and the deepest under the rest height
local function tally(figures: Figures, ends: Ends, overlaps: boolean, depth: number?)
	ends.checked += 1
	if overlaps then
		ends.overlaps += 1
	end

	if depth then
		ends.sunk += 1
		figures.deepest = math.max(figures.deepest, depth)

		if depth > SKIN then
			ends.deep += 1
		end
	end
end

--[[
    One walk from its settled start: a heading and a sprint, then its steps,
    each one's program drawn and only Step.advance timed, then its counts
    and checks, ending early once the body passes the wire's bounds
--]]

local function walk(world: World, state: StepState, command: Command, context: Context, figures: Figures, last: Pressed)
	local config: Config = context.config
	local chances: Chances = config.chances
	local draws: () -> number = context.draws
	local clock: () -> number = context.clock
	local low: vector, high: vector = context.low, context.high
	local samples: { number }, ground: { number } = figures.samples, figures.ground

	-- Against the command at rest the start's idle steps ran, so the first step presses what it holds
	command.yaw = draws() * TURN
	command.sprint = draws() < chances.sprint
	last.jump, last.crouch, last.sprint, last.aim = false, false, false, false

	local overlaps: boolean, depth: number? = false, nil
	for _ = 1, config.steps do
		G1.program(command, draws, chances, last)

		local at: vector = state.position
		local counted: boolean = at.x >= low.x and at.x <= high.x and at.z >= low.z and at.z <= high.z
		local wasGrounded: boolean = state.grounded

		local began: number = clock()
		local _: number, stuck: number? = Step.advance(state, command, world)
		local took: number = clock() - began
		command.number += 1

		if stuck ~= nil then
			figures.reports += 1
		end

		local feet: vector = state.position
		if counted then
			table.insert(samples, took)

			if state.grounded then
				figures.grounded += 1

				if wasGrounded then
					table.insert(ground, took)
				end
			end

			if feet.y < config.sea then
				figures.under += 1
			end
		else
			figures.outside += 1
		end

		overlaps, depth = G1.inside(world, state)
		tally(figures, figures.stepEnds, overlaps, depth)

		if
			math.abs(feet.x) > PLAY_BOUND
			or math.abs(feet.z) > PLAY_BOUND
			or feet.y < HEIGHT_MIN
			or feet.y > HEIGHT_MAX
		then
			figures.early += 1
			break
		end
	end

	tally(figures, figures.walkEnds, overlaps, depth)
end

-- Figures with nothing gathered yet
function G1.figures(): Figures
	return {
		draws = 0,
		started = 0,
		noGround = 0,
		sea = 0,
		stuck = 0,
		unsettled = 0,
		probe = nil,
		samples = {},
		ground = {},
		grounded = 0,
		under = 0,
		outside = 0,
		early = 0,
		stepEnds = newEnds(),
		walkEnds = newEnds(),
		deepest = 0,
		reports = 0,
	}
end

-- A command at rest, numbered 1, as a walk's body first runs, with no presses and none of the game's fields
function G1.command(): Command
	return {
		number = 1,
		forward = 0,
		right = 0,
		jump = false,
		crouch = false,
		sprint = false,
		aim = false,
		pressed = { jump = false, crouch = false, sprint = false, aim = false },
		yaw = 0,
		pitch = 0,
		lean = 0,
		headYaw = 0,
		headPitch = 0,
		fields = {},
	}
end

--[[
    One step's program in the command, in a fixed order of draws: a new
    heading with sprint drawn again only at a turn, a crouch toggle, a jump
    for this step alone and an idle step that keeps the heading. Its presses
    are the levels held now and not in last, the levels before, which it
    then takes, as the server derives them
--]]

function G1.program(command: Command, draws: () -> number, chances: Chances, last: Pressed)
	if draws() < chances.turn then
		command.yaw = draws() * TURN
		command.sprint = draws() < chances.sprint
	end

	if draws() < chances.crouch then
		command.crouch = not command.crouch
	end

	command.jump = draws() < chances.jump
	command.forward = draws() < chances.idle and 0 or 1

	local pressed: Pressed = command.pressed
	pressed.jump = command.jump and not last.jump
	pressed.crouch = command.crouch and not last.crouch
	pressed.sprint = command.sprint and not last.sprint
	pressed.aim = command.aim and not last.aim
	last.jump, last.crouch, last.sprint, last.aim = command.jump, command.crouch, command.sprint, command.aim
end

--[[
    One start draw: a spot on the island's box, the standing hull dropped
    on it from over the box's top, and a body built there as a spawn builds
    one, through its exact depenetration, then idle steps on the walk's
    command until it is on the ground. Gives the body, or why there is none
--]]

function G1.start(world: World, command: Command, context: Context): (StepState?, Refusal?)
	local config: Config = context.config
	local settings: Settings = world.settings
	local low: vector, high: vector = context.low, context.high
	local x: number = low.x + (high.x - low.x) * context.draws()
	local z: number = low.z + (high.z - low.z) * context.draws()

	local top: number = high.y + config.clearance
	local reach: number = top - low.y + config.clearance
	local height: number = settings.standing
	local width: number = settings.radius + settings.radius
	local center: vector = vector.create(x, top + height / 2, z)
	local size: vector = vector.create(width, height, width)

	local hit: Hit? = world.collision.sweep(center, size, vector.create(0, -reach, 0))
	if not hit then
		return nil, "noGround"
	end

	local ground: number = top - hit.distance
	if ground < config.sea then
		return nil, "sea"
	end

	local feet: number = ground + config.lift
	local state: StepState = State.new()
	state.position = vector.create(x, feet, z)
	state.apex = feet
	state.groundHeight = feet
	state.eyeHeight = Math.quantizeEye(settings.eyeStanding)
	fill(state.block, context.shared.fields.rules)
	fill(state.fields, context.shared.fields.server)

	if Collide.depenetrate(state, world, true) ~= nil then
		return nil, "stuck"
	end

	for _ = 1, config.settle do
		if state.grounded then
			break
		end

		Step.advance(state, command, world)
		command.number += 1
	end

	if not state.grounded then
		return nil, "unsettled"
	end

	return state, nil
end

--[[
    Whether a body's hull where it stands is inside geometry by the exact
    overlap query, and how far its feet sit under the rest height under it,
    the step's own test, nil when they sit at it or over it
--]]

function G1.inside(world: World, state: StepState): (boolean, number?)
	local center: vector, size: vector = hull(world, state)
	local overlaps: boolean = world.collision.overlap(center, size)
	local rest: number? = world.collision.rest(center, size)
	local feet: number = state.position.y

	if rest and rest > feet then
		return overlaps, rest - feet
	end

	return overlaps, nil
end

--[[
    The run: start draws until every walk has started, each walk stepped
    on a server world of the context's own with no other body, waiting
    before a walk's start once a slice is spent. Fills the figures as it
    goes, and errors once the draws a walk may average are spent
--]]

function G1.run(context: Context, figures: Figures)
	local config: Config = context.config
	local shared: Tread.Shared = context.shared
	local world: World = World.new(shared.step, shared.rates.simulation, context.collision, nil, shared.rules, true)
	local clock: () -> number = context.clock
	local budget: number = config.walks * config.tries
	local last: Pressed = { jump = false, crouch = false, sprint = false, aim = false }
	local sliced: number = clock()

	while figures.started < config.walks do
		if clock() - sliced >= config.slice then
			context.pause()
			sliced = clock()
		end

		if figures.draws >= budget then
			error(`{figures.draws} start draws found {figures.started} of the {config.walks} walks' starts`, 0)
		end

		figures.draws += 1
		local command: Command = G1.command()
		local state: StepState?, refusal: Refusal? = G1.start(world, command, context)

		if state then
			figures.started += 1
			if not figures.probe then
				figures.probe = probe(world, state, config.sink)
			end

			walk(world, state, command, context, figures, last)
		elseif refusal == "noGround" then
			figures.noGround += 1
		elseif refusal == "sea" then
			figures.sea += 1
		elseif refusal == "stuck" then
			figures.stuck += 1
		else
			figures.unsettled += 1
		end
	end
end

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

function G1.lines(figures: Figures, context: Context, report: Report): { string }
	local config: Config = context.config
	local where: string = report.studio and "Studio" or "a live server"
	local job: string = report.job ~= "" and report.job or "none"
	local count: number = #figures.samples
	local groundCount: number = #figures.ground
	local steps: Ends = figures.stepEnds
	local walks: Ends = figures.walkEnds

	local server: string = `{where}, place version {report.version}, job {job}, {report.players} real players in`
	local rate: number = context.shared.rates.simulation
	local timed: string = "Step.advance timed alone, one body and no other, on the dev shared table's step settings"
		.. ` and rules at {rate} Hz, engine casts over Workspace.Terrain alone and no water, every src/Step module it`
		.. " runs under --!native and the dev rules without it"
	local program: string = `seed {config.seed}, {config.walks} walks of {config.steps} steps in a row`

	local starts: string = `{figures.started} walks started from {figures.draws} draws, {figures.noGround} found no`
		.. ` ground, {figures.sea} under the sea line at {config.sea} studs, {figures.stuck} stuck at the start,`
		.. ` {figures.unsettled} not on the ground after {config.settle} steps`
	local island: string = `{NAME} island: {report.cells} terrain cells, land {place(context.low)} to`
		.. ` {place(context.high)}; {starts}; {probed(figures.probe, config.sink)}`

	if figures.draws > 0 and figures.noGround == figures.draws then
		local missed: string =
			`every one of the {figures.draws} drop casts found no ground over the {report.cells} cells`
		island ..= `; {missed}, so the step's sweep, an engine Blockcast, met no terrain anywhere it was cast`
	end

	local times: string = `{spread(figures.samples)} over {count} steps, {figures.grounded} ending on the ground and`
		.. ` {count - figures.grounded} off it, {figures.under} with the feet under the sea line`
	local grounded: string = `over the {groundCount} of them that started and ended on the ground,`
		.. ` {spread(figures.ground)}`
	local clause: string = `against G1's {config.lines.average} µs average and {config.lines.p99} µs p99`

	local query: string = `{steps.overlaps} of {steps.checked} step ends and {walks.overlaps} of {walks.checked}`
		.. " walk ends by the exact overlap query"
	local sunk: string = `{steps.sunk} step ends and {walks.sunk} walk ends under the rest height, {steps.deep} and`
		.. ` {walks.deep} of them past the {SKIN}-stud skin, deepest {string.format(DEPTH_FIGURE, figures.deepest)} studs`

	return {
		`{NAME}: {server}; {timed}; {program}`,
		`{NAME} calibration before: {report.before}`,
		island,
		`{NAME} steps on terrain: {times}; {grounded}; {clause}`,
		`{NAME} steps left out: {figures.outside} began outside the island's box on X or Z; {figures.early} walks`
			.. " ended early past the wire's bounds",
		`{NAME} end positions inside geometry: {query}; {sunk}; {figures.reports} stuck reports from the step`,
		`{NAME} calibration after: {report.after}`,
		`{NAME} finished in {string.format(SECONDS_FIGURE, report.seconds)} s, {report.heartbeats} Heartbeats waited`,
	}
end

return G1
