--[[
    The step's move modes: each mode's tick, which a walking body's tick
    runs by its mode, and the slide off a head, the landing and the cut
    rise they share
--]]

--!strict
--!native
local Collide = require(script.Parent.Collide)
local Constants = require(script.Parent.Parent.Constants)
local Ladder = require(script.Parent.Ladder)
local Mantle = require(script.Parent.Mantle)
local Math = require(script.Parent.Math)
local Scratch = require(script.Parent.Scratch)
local Slide = require(script.Parent.Slide)
local State = require(script.Parent.State)
local Swim = require(script.Parent.Swim)

local COUNTERS: number = 2 ^ Constants.COUNTER_BITS -- The jump and land counters wrap here
local CUT: number = Constants.POSITION_QUANTUM -- How far short of its move a rise ends when cut, past float32 rounding

type Allow = State.Allow
type Command = State.Command
type Mode = State.Mode
type Settings = State.Settings
type State = State.State
type World = State.World

-- One mode's tick, which the dispatch runs by the body's mode
export type Run = (state: State, command: Command, world: World) -> ()

local Modes = {}

local RuleAllow: Allow = Scratch.ruleAllow -- What the rules function permits this tick

--[[
    A body left standing on another's hull top slides off it outward at the
    game's head slide, away from the other's center, or ahead along its
    facing when it stands dead on it, so it may jump from a head but never
    rest there
--]]

local function slideOff(state: State, world: World, below: State?)
	local slide: number = world.settings.headSlide
	if not below or not state.grounded or not (slide > 0) then
		return
	end

	local at: vector = state.position
	local under: vector = below.position
	local awayX: number = at.x - under.x
	local awayZ: number = at.z - under.z
	local apart: number = math.sqrt(awayX * awayX + awayZ * awayZ)

	if apart > 0 then
		awayX /= apart
		awayZ /= apart
	else
		awayX, awayZ = -Scratch.sine, -Scratch.cosine
	end

	local reach: number = slide * world.delta
	Collide.move(state, vector.create(awayX * reach, 0, awayZ * reach), world)

	if not state.grounded then
		state.mode = "Air"
	end
end

--[[
    A landing, which counts only after the game's landing airtime: it adds
    to the land counter, is heavy when it met the ground faster than any
    jump on level ground lands, and keeps that speed for the tick's caller
--]]

local function land(state: State, world: World, falling: number)
	local settings: Settings = world.settings
	if state.airTicks < math.round(settings.landing / world.delta) then
		return
	end

	-- A jump on level ground lands under its own speed plus the one tick of gravity its last tick adds
	local fastestJump: number = settings.jump + Scratch.gravity * world.delta

	state.lands = (state.lands + 1) % COUNTERS
	state.heavy = falling >= fastestJump
	Scratch.landed = falling
end

Modes.land = land

--[[
    A rise something above cut short ends there: when a move up from feet
    at from came short of up, a ceiling, an overhang or another body's hull
    stopped it, so the upward speed drops to 0 and the body falls from the
    next tick
--]]

local function bump(state: State, from: number, up: number)
	local velocity: vector = state.velocity
	if up > 0 and velocity.y > 0 and state.position.y - from < up - CUT then
		state.velocity = vector.create(velocity.x, 0, velocity.z)
	end
end

--[[
    Ground: the level velocity set to the move at once, a jump taking the
    body into the air under its first tick of gravity, moving by the
    average of its speeds before and after it, and ending its rise against
    anything above, then the walk with its step up and snap, or the fall a
    jump starts
--]]

local function ground(state: State, _: Command, world: World)
	local settings: Settings = world.settings
	local delta: number = world.delta
	local upward: number = 0
	local rise: number = 0

	if Scratch.jumping then
		upward = settings.jump - Scratch.gravity * delta
		rise = (settings.jump + upward) / 2 * delta
		state.grounded = false
		state.jumps = (state.jumps + 1) % COUNTERS
	end

	local from: number = state.position.y
	state.velocity = vector.create(Scratch.targetX, upward, Scratch.targetZ)
	local below: State? =
		Collide.move(state, vector.create(Scratch.targetX * delta, rise, Scratch.targetZ * delta), world)
	bump(state, from, rise)

	if state.grounded then
		state.mode = "Ground"
	else
		state.mode = "Air"
	end

	slideOff(state, world, below)
end

--[[
    Air: the level velocity eased toward the move at the game's air ease,
    the upward speed, or a jump the rules allow, taking the tick's gravity
    to the terminal speed, the body moving by the average of the two, then
    the fall with its ground probe, a rise ended against anything above,
    and a landing when it finds ground
--]]

local function air(state: State, _: Command, world: World)
	local settings: Settings = world.settings
	local delta: number = world.delta
	local velocity: vector = state.velocity
	local ease: number = math.min(settings.airEase * delta, 1)
	local vx: number = Math.lerp(velocity.x, Scratch.targetX, ease)
	local vz: number = Math.lerp(velocity.z, Scratch.targetZ, ease)
	local before: number = velocity.y

	if Scratch.jumping then
		before = settings.jump
		state.jumps = (state.jumps + 1) % COUNTERS
	end

	local vy: number = math.max(before - Scratch.gravity * delta, -settings.terminal)
	local rise: number = (before + vy) / 2 * delta

	local from: number = state.position.y
	state.velocity = vector.create(vx, vy, vz)
	local below: State? = Collide.move(state, vector.create(vx * delta, rise, vz * delta), world)
	bump(state, from, rise)
	if not state.grounded then
		return
	end

	state.mode = "Ground"
	land(state, world, -vy)
	slideOff(state, world, below)
end

-- Swim: the tick's move along the look from the water where the tick started
local function swim(state: State, command: Command, world: World)
	Swim.run(state, command, world, Scratch.surface, Scratch.moveForward, Scratch.moveRight, Scratch.speed)
end

-- Ladder: the climb, and a jump off it, which the jump counter counts
local function ladder(state: State, command: Command, world: World)
	if Ladder.run(state, command, world, Scratch.moveForward, Scratch.speed, Scratch.jumping, Scratch.gravity) then
		state.jumps = (state.jumps + 1) % COUNTERS
	end
end

--[[
    Slide: a jump press the mantle search before the move found no ledge
    for leaves with the slide's own speed held to its top, and crouch let
    go, sprint pressed or a posture no longer crouched hands the tick to the
    walk. Otherwise the slide's own tick runs, steered by the move input
--]]

local function slide(state: State, command: Command, world: World)
	if Scratch.jumping then
		Scratch.targetX, Scratch.targetZ = Slide.held(state, world.settings)
		ground(state, command, world)

		return
	elseif not command.crouch or command.pressed.sprint or state.posture ~= "Crouch" then
		state.mode = "Ground"
		ground(state, command, world)

		return
	end

	local steerX: number = Scratch.moveRight * Scratch.cosine - Scratch.moveForward * Scratch.sine
	local steerZ: number = -(Scratch.moveRight * Scratch.sine + Scratch.moveForward * Scratch.cosine)
	local below: State? = Slide.run(state, world, steerX, steerZ, Scratch.gravity)

	slideOff(state, world, below)
	Scratch.airborne = not state.grounded
end

--[[
    Whether a ground tick starts a crouch slide: Tread's own physics and the
    rules allowing both the slide and the crouch, the body crouched, and
    crouch pressed, or held on the first ground tick after the air
--]]

local function starts(state: State, command: Command): boolean
	local pressed: boolean = command.pressed.crouch or (command.crouch and state.groundTicks == 1)

	return Scratch.slidable and RuleAllow.slide and RuleAllow.crouch and state.posture == "Crouch" and pressed
end

-- Ground: a crouch slide where one starts, its first tick run at once, and the walk otherwise
local function onGround(state: State, command: Command, world: World)
	if not Scratch.jumping and starts(state, command) then
		Scratch.began = true
		Slide.start(state, world.settings)
		slide(state, command, world)

		return
	end

	ground(state, command, world)
end

-- Each mode's tick by its name, which a mode outside it errors naming
local MODES: { [Mode]: Run } = {
	Ground = onGround,
	Air = air,
	Swim = swim,
	Ladder = ladder,
	Mantle = Mantle.run,
	Slide = slide,
}

Modes.byMode = MODES

return Modes
