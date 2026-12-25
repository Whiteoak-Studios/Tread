--[[
    G1's walks on the build's real step: seeded starts dropped onto the
    island, each step's program of presses, Step.advance timed alone and the
    end-position checks after each step, gathered into the run's figures
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Collide = require(Packages.Tread.Step.Collide)
local Constants = require(Packages.Tread.Constants)
local Math = require(Packages.Tread.Step.Math)
local Merge = require(Packages.Tread.Functions.Merge)
local State = require(Packages.Tread.Step.State)
local Step = require(Packages.Tread.Step)
local World = require(Packages.Tread.Step.World)

local Checks = require(script.Checks)
local Lines = require(script.Lines)
local Types = require(script.Parent.Config.Types.G1)

local PLAY_BOUND: number = Constants.PLAY_BOUND
local HEIGHT_MIN: number = Constants.HEIGHT_MIN
local HEIGHT_MAX: number = Constants.HEIGHT_MAX
local TURN: number = 2 * math.pi -- Radians a heading is drawn over

export type Config = Types.Config
export type Context = Types.Context
export type Figures = Types.Figures
export type Report = Types.Report

type Chances = Types.Chances
type Command = State.Command
type Hit = State.Hit
type Pressed = State.Pressed
type Refusal = Types.Refusal
type Settings = State.Settings
type StepState = State.State
type World = State.World

local G1 = {}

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

--[[
    One walk from its settled start: a heading and a sprint, then its steps,
    each one's program drawn and only Step.advance timed, then its counts
    and checks, ending early once the body reaches a play edge or leaves the height range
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
		Checks.tally(figures, figures.stepEnds, overlaps, depth)

		if
			math.abs(feet.x) >= PLAY_BOUND
			or math.abs(feet.z) >= PLAY_BOUND
			or feet.y < HEIGHT_MIN
			or feet.y > HEIGHT_MAX
		then
			figures.early += 1
			break
		end
	end

	Checks.tally(figures, figures.walkEnds, overlaps, depth)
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
		stepEnds = Checks.newEnds(),
		walkEnds = Checks.newEnds(),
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
	local x: number = Math.lerp(low.x, high.x, context.draws())
	local z: number = Math.lerp(low.z, high.z, context.draws())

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
	local center: vector, size: vector = Checks.hull(world, state)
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
				figures.probe = Checks.probe(world, state, config.sink)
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

-- Every function a part lists is defined with its signature, and every function a file defines is listed
local _: Types.Own, _: Types.Lines = G1, Lines
local _: typeof(G1), _: typeof(Lines) = G1 :: Types.Own, Lines :: Types.Lines

-- Each sibling's functions join the module's table, and a name defined twice stops the load
Merge(G1, { Lines }, "G1")

return G1 :: Types.G1
