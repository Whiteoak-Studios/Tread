--[[
    The shared step: one tick of a body in place from its command, the same
    on the server, in the owner's prediction and for NPCs, ending with the
    whole state at OwnerState's precisions
--]]

--!strict
--!native
local Collide = require(script.Collide)
local Constants = require(script.Parent.Constants)
local Hulls = require(script.Hulls)
local Mantle = require(script.Mantle)
local Math = require(script.Math)
local Platforms = require(script.Platforms)
local Scratch = require(script.Scratch)
local Slide = require(script.Slide)
local State = require(script.State)
local Swim = require(script.Swim)
local Walk = require(script.Walk)

local ANGLE_STEPS: number = Constants.ANGLE_STEPS
local LEAN_STEPS: number = Constants.LEAN_STEPS
local EYE_QUANTUM: number = Constants.EYE_QUANTUM
local TURN: number = Math.TURN
local TIMER_LIMIT: number = Constants.TIMER_LIMIT
local AIR: Enum.Material = Enum.Material.Air -- The ground's material off the ground

type Command = State.Command
type MoveMode = State.MoveMode
type Settings = State.Settings
type State = State.State
type World = State.World

local Step = {}

-- A value less itself is 0 only when the value is finite
local function finite(value: number): boolean
	return value - value == 0
end

--[[
    Refuses a command the step cannot run: a move axis past -1 to 1, any
    input that is not finite, or no presses set beside its levels
--]]

local function check(command: Command)
	if not finite(command.forward) or math.abs(command.forward) > 1 then
		error(`A command's forward must be a finite number from -1 to 1, and got {command.forward}`)
	elseif not finite(command.right) or math.abs(command.right) > 1 then
		error(`A command's right must be a finite number from -1 to 1, and got {command.right}`)
	elseif not finite(command.yaw) then
		error(`A command's yaw must be finite, and got {command.yaw}`)
	elseif not finite(command.pitch) then
		error(`A command's pitch must be finite, and got {command.pitch}`)
	elseif not finite(command.lean) then
		error(`A command's lean must be finite, and got {command.lean}`)
	elseif not finite(command.headYaw) then
		error(`A command's head yaw must be finite, and got {command.headYaw}`)
	elseif not finite(command.headPitch) then
		error(`A command's head pitch must be finite, and got {command.headPitch}`)
	elseif type(command.pressed) ~= "table" then
		error(`A command needs the presses its handler derived, and got a {typeof(command.pressed)}`)
	end
end

--[[
    The tick's look: the facing from the command's yaw, which a mantle
    holds instead, the head offset clamped in place to the game's cone, the
    lean held to its limit and its rate and to 0 while the head offset is
    not, and the move axes scaled back to a length of 1, so a longer move
    gains nothing
--]]

local function face(state: State, command: Command, settings: Settings, delta: number)
	-- A mantle's path runs along the facing it started with
	if state.mode ~= "Mantle" then
		state.facing = command.yaw
	end

	Scratch.sine = Math.sin(command.yaw)
	Scratch.cosine = Math.cos(command.yaw)

	local cone: number = settings.headCone
	command.headYaw = math.clamp(command.headYaw, -cone, cone)
	command.headPitch = math.clamp(command.headPitch, -cone, cone)

	if command.headYaw ~= 0 or command.headPitch ~= 0 then
		state.lean = 0
	else
		local limit: number = settings.lean
		local most: number = settings.leanRate * delta
		local wanted: number = math.clamp(command.lean, -limit, limit)
		state.lean = math.clamp(wanted, state.lean - most, state.lean + most)
	end

	local forward: number, right: number = command.forward, command.right
	local length: number = math.sqrt(forward * forward + right * right)
	if length > 1 then
		forward /= length
		right /= length
	end

	Scratch.moveForward, Scratch.moveRight = forward, right
end

--[[
    Noclip: the body flies along the whole look at the walk or sprint speed
    and through every surface, with no gravity, no ground, no ladder, no
    fall to count and no rules, which only the staff modes skip
--]]

local function noclip(state: State, command: Command, world: World)
	local settings: Settings = world.settings
	local delta: number = world.delta
	local flying: number = command.sprint and settings.sprint or settings.walk
	local ahead: number = Scratch.moveForward * Math.cos(command.pitch)

	local vx: number = (Scratch.moveRight * Scratch.cosine - ahead * Scratch.sine) * flying
	local vy: number = Scratch.moveForward * Math.sin(command.pitch) * flying
	local vz: number = -(Scratch.moveRight * Scratch.sine + ahead * Scratch.cosine) * flying
	local at: vector = state.position

	state.velocity = vector.create(vx, vy, vz)
	state.position = vector.create(at.x + vx * delta, at.y + vy * delta, at.z + vz * delta)
	state.mode = "Air"
	state.ladder = 0
	state.grounded = false
	state.groundNormal = vector.zero
	state.groundMaterial = AIR
	state.sprint = command.sprint
	state.aim = command.aim
	state.airTicks = 0
	state.groundTicks = 0
	state.apex = state.position.y
end

--[[
    Parked: the body holds still where it is, whatever its command says,
    with no fall to count, and a mantle it was in ends there, as a slide
    does on the ground with its cooldown started
--]]

local function park(state: State, world: World)
	if state.mode == "Mantle" then
		Mantle.cancel(state)
	elseif state.mode == "Slide" then
		state.mode = "Ground"
		Slide.finish(state, world)
	end

	state.velocity = vector.zero
	state.sprint = false
	state.aim = false
	state.airTicks = 0
	state.apex = state.position.y
end

--[[
    The eye eases toward its posture's height at the game's eye ease, a
    swimmer's the crouched one, by at least a quantum a tick until it is
    there, while the hull changes size at once
--]]

local function ease(state: State, world: World)
	local settings: Settings = world.settings
	local target: number = settings.eyeCrouched
	if state.posture == "Stand" and state.mode ~= "Swim" then
		target = settings.eyeStanding
	elseif state.posture == "Downed" then
		target = settings.eyeDowned
	end

	target = Math.quantizeEye(target)

	local previous: number = state.eyeHeight
	local share: number = math.min(settings.eyeEase * world.delta, 1)
	local eased: number = Math.quantizeEye(Math.lerp(previous, target, share))

	-- Too near for the ease to move it a whole quantum, so it takes one
	if eased == previous and previous ~= target then
		eased = previous + math.sign(target - previous) * EYE_QUANTUM
	end

	state.eyeHeight = eased
end

--[[
    Rounds the whole state to OwnerState's precisions, so the owner's replay
    starts from exactly what the server sent: position, apex and the last
    ground's height to 1/512 stud, velocity to 1/64 stud a second, facing to
    a u16 angle, lean to its i8 steps, the eye and the mantle's rise to 1/32
    stud, and each timer to its u8
--]]

local function quantize(state: State, settings: Settings)
	local at: vector = state.position
	local velocity: vector = state.velocity
	state.position = vector.create(Math.quantize(at.x), Math.quantize(at.y), Math.quantize(at.z))
	state.velocity = vector.create(
		Math.quantizeVelocity(velocity.x),
		Math.quantizeVelocity(velocity.y),
		Math.quantizeVelocity(velocity.z)
	)

	local angle: number = math.round(state.facing / TURN * ANGLE_STEPS) % ANGLE_STEPS
	state.facing = angle * TURN / ANGLE_STEPS

	local limit: number = settings.lean
	if limit > 0 then
		state.lean = math.round(state.lean / limit * LEAN_STEPS) * limit / LEAN_STEPS
	else
		state.lean = 0
	end

	state.apex = Math.quantize(state.apex)
	state.groundHeight = Math.quantize(state.groundHeight)
	state.eyeHeight = Math.quantizeEye(state.eyeHeight)
	state.mantleRise = Math.quantizeEye(state.mantleRise)
	state.groundTicks = math.min(state.groundTicks, TIMER_LIMIT)
	state.airTicks = math.min(state.airTicks, TIMER_LIMIT)
	state.mantleTicks = math.min(state.mantleTicks, TIMER_LIMIT)
	state.slideCooldown = math.min(state.slideCooldown, TIMER_LIMIT)
end

--[[
    A walking body that moved, checked where the rounding left it, since the
    rounding can carry its hull across a face it ended a fraction of a
    quantum from and every later cast ignores a part the hull starts inside.
    A hull the exact overlap query finds inside is depenetrated to a spot on
    the quantum. Gives back how far it sank when no spot was clear
--]]

local function settle(state: State, world: World): number?
	local settings: Settings = world.settings
	local height: number = Hulls.height(state, settings)
	local width: number = settings.radius + settings.radius
	local feet: vector = state.position
	local center: vector = vector.create(feet.x, feet.y + height / 2, feet.z)

	if not world.collision.overlap(center, vector.create(width, height, width)) then
		return nil
	end

	local sank: number? = Collide.depenetrate(state, world, true)
	local y: number = state.position.y
	state.apex = math.max(state.apex, y)

	-- A spot up from the ground is still where the body last stood, which a mantle counts from
	if state.grounded then
		state.groundHeight = y
	end

	return sank
end

--[[
    Moves a body one tick in place from its command and the world, under
    the gravity the world gives its tick, the same on every realm,
    allocating nothing: a tick off the slide's cooldown, its look, then its
    move mode's move, the eye eased, the water level, and the whole state
    rounded to OwnerState's precisions, then a walking body that moved
    settled out of any part the rounding carried it into. The command's
    head offset is clamped to the game's cone in place, and a move mode
    other than walking ends a mantle, a slide and a ride. An optional fourth
    argument, exact, of true runs depenetration's exact overlap check on a
    walking step whatever the command's number, once on a step that runs it
    anyway; left out or false, the step is the one every other caller takes.
    It is a tail, so pcall and xpcall still take the step with three.
    Gives back the speed the body landed at, 0 for no landing that counted,
    and how far it sank when depenetration found no clear spot, nil when it
    is clear
--]]

function Step.advance(state: State, command: Command, world: World, ...: boolean?): (number, number?)
	check(command)

	local exact: boolean? = ...
	local settings: Settings = world.settings
	local moveMode: MoveMode = state.moveMode
	local stuck: number? = nil
	local start: vector = state.position

	state.command = command.number
	state.tick = world.tick
	Scratch.landed = 0

	-- A tick before the latest change, as a replay steps, keeps the gravity before it
	local changedAt: number? = world.gravityAt
	if changedAt ~= nil and Platforms.tick(world) < changedAt then
		Scratch.gravity = world.gravityBefore
	else
		Scratch.gravity = world.gravity
	end

	-- The cooldown runs down in every move mode, so a staff mode's ticks count toward it
	if state.slideCooldown > 0 then
		state.slideCooldown -= 1
	end

	if moveMode == "Walk" then
		face(state, command, settings, world.delta)
		stuck = Walk.run(state, command, world, exact)
		ease(state, world)
		state.waterLevel = Swim.level(state, Scratch.surface)
	elseif moveMode == "Noclip" then
		if state.mode == "Mantle" then
			Mantle.cancel(state)
		elseif state.mode == "Slide" then
			Slide.finish(state, world)
		end

		state.platform = 0
		face(state, command, settings, world.delta)
		noclip(state, command, world)
		Scratch.surface = Swim.surface(state, world)
		ease(state, world)
		state.waterLevel = Swim.level(state, Scratch.surface)
	elseif moveMode == "Parked" then
		state.platform = 0
		park(state, world)
	else
		error(`The step has no move mode {moveMode}`)
	end

	quantize(state, settings)

	-- The start and the rounded end are what an owner's replay shares with the server, so every realm settles alike
	if moveMode == "Walk" and state.position ~= start then
		stuck = settle(state, world) or stuck
	end

	return Scratch.landed, stuck
end

return Step
