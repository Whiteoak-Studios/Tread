--[[
    A walking body's tick: its carry and depenetration, the rules' cap and
    permits, its posture and a mantle or a ladder to enter, its mode's move,
    the water it enters or leaves, its timers and the platform it stands on
--]]

--!strict
--!native
local Collide = require(script.Parent.Collide)
local Constants = require(script.Parent.Parent.Constants)
local Hulls = require(script.Parent.Hulls)
local Ladder = require(script.Parent.Ladder)
local Mantle = require(script.Parent.Mantle)
local Modes = require(script.Parent.Modes)
local Platforms = require(script.Parent.Platforms)
local Scratch = require(script.Parent.Scratch)
local Slide = require(script.Parent.Slide)
local State = require(script.Parent.State)
local Stride = require(script.Parent.Stride)
local Swim = require(script.Parent.Swim)

local SKIN: number = Constants.SKIN
local EXACT_EVERY: number = Constants.EXACT_EVERY
local WATER: Enum.Material = Enum.Material.Water -- The material a body meets entering water

type Allow = State.Allow
type Command = State.Command
type Mode = State.Mode
type RuleStep = State.RuleStep
type Run = Modes.Run
type Settings = State.Settings
type State = State.State
type World = State.World

local Walk = {}

local deep: boolean = false -- Whether the tick starts with the feet deeper in water than a crouch is allowed

-- What the rules function reads and what it permits, filled each tick so a step makes no table
local RuleInput: RuleStep = {} :: RuleStep
local RuleAllow: Allow = Scratch.ruleAllow

-- Each mode's tick by its name, which a mode outside it errors naming
local MODES: { [Mode]: Run } = Modes.byMode

--[[
    Runs the game's rules function on what Tread's own physics permits: a
    jump only on the ground or a ladder, sprint only standing and in a
    direction the shared settings permit, a crouch for
    any posture but downed with the feet no deeper than a crouch allows, a
    stand for any posture but downed, and a crouch slide's start where the
    slide's own rules let one. Gives back the speed cap it returns
--]]

local function rule(state: State, command: Command, world: World): number
	RuleInput.command = command
	RuleInput.pressed = command.pressed
	RuleInput.grounded = state.grounded
	RuleInput.mode = state.mode
	RuleInput.posture = state.posture
	RuleInput.airTicks = state.airTicks
	RuleInput.groundTicks = state.groundTicks
	RuleInput.fields = state.fields
	RuleInput.held = state.held
	RuleInput.block = state.block
	RuleInput.isNpc = state.npc

	-- The decoded forward axis keeps its sign through diagonal normalization
	local blocked: boolean = world.settings.sprintForwardOnly == true
		and (state.mode == "Ground" or state.mode == "Air")
		and Scratch.moveForward <= 0

	RuleAllow.jump = state.grounded or state.mode == "Ladder"
	RuleAllow.sprint = state.posture == "Stand" and not blocked
	RuleAllow.crouch = state.posture ~= "Downed" and not deep
	RuleAllow.stand = state.posture ~= "Downed"
	Scratch.slidable = Slide.allows(state, world)
	RuleAllow.slide = Scratch.slidable

	local cap: number = world.rules(RuleInput, RuleAllow)
	if blocked then
		RuleAllow.sprint = false
	end

	if type(cap) ~= "number" or not (cap >= 0) then
		error(`The rules function must return a speed cap of 0 or more, and got {cap}`)
	end

	return cap
end

--[[
    Whether a crouched body has room to stand where it is: the standing
    hull, with a skin over its top so it keeps one under a ceiling, clear
    of the world and of the other live hulls
--]]

local function roomToStand(state: State, world: World): boolean
	local settings: Settings = world.settings
	local width: number = settings.radius + settings.radius
	local height: number = settings.standing + SKIN
	local feet: vector = state.position
	local center: vector = vector.create(feet.x, feet.y + height / 2, feet.z)

	if not Collide.clear(center, vector.create(width, height, width), world) then
		return false
	end

	state.posture = "Stand"
	local blocked: boolean = Hulls.block(state, world)
	state.posture = "Crouch"

	return not blocked
end

--[[
    Posture follows the crouch level, or a crouch press carried in, with
    the feet kept in place, and water too deep for a crouch refuses it.
    Standing up takes the rules' permit and room for the standing hull, and
    downed is the game's to set and clear
--]]

local function pose(state: State, command: Command, world: World)
	local crouching: boolean = (command.crouch or command.pressed.crouch) and not deep

	if state.posture == "Stand" then
		if crouching and RuleAllow.crouch then
			state.posture = "Crouch"
		end
	elseif state.posture == "Crouch" then
		if not crouching and RuleAllow.stand and roomToStand(state, world) then
			state.posture = "Stand"
		end
	end
end

--[[
    Into a mantle or onto a ladder before the move, from the ground, a
    slide, the air or the water and never downed: a jump press tries the
    mantle, and a walk into a ladder's box while facing it starts the climb
--]]

local function enter(state: State, command: Command, world: World)
	local mode: Mode = state.mode
	local entering: boolean = mode == "Ground" or mode == "Slide" or mode == "Air" or mode == "Swim"
	if state.posture == "Downed" or not entering then
		return
	end

	if command.pressed.jump then
		Mantle.start(state, world)
	else
		Ladder.mount(state, command, world, Scratch.moveForward)
	end
end

--[[
    Into and out of the water after the move. Feet in water at least the
    game's swim depth deep start a swim from the ground, a slide or the
    air, keeping the game's entry share of the velocity, and a fall that
    ends there lands with water as its material. A swimmer leaves once the
    water is shallower than the leave depth or its feet are out, standing
    up where the standing hull fits
--]]

local function wade(state: State, world: World)
	local mode: Mode = state.mode
	if mode ~= "Ground" and mode ~= "Slide" and mode ~= "Air" and mode ~= "Swim" then
		return
	end

	local settings: Settings = world.settings
	local top: number? = Scratch.surface
	local feet: vector = state.position

	if mode == "Swim" then
		if top and feet.y < top and Swim.depth(state, world, top) >= settings.swimLeave then
			return
		end

		if state.grounded then
			state.mode = "Ground"
		else
			state.mode = "Air"
		end

		-- The standing hull returns with the posture, which needs its room
		if state.posture == "Stand" then
			state.posture = "Crouch"
			if roomToStand(state, world) then
				state.posture = "Stand"
			end
		end

		return
	end

	if not top or feet.y >= top or Swim.depth(state, world, top) < settings.swimEnter then
		return
	end

	if mode == "Air" then
		Modes.land(state, world, -state.velocity.y)
	end

	state.velocity *= settings.waterEntry
	state.mode = "Swim"
	state.grounded = false
	state.groundNormal = vector.zero
	state.groundMaterial = WATER
end

--[[
    Tread's timers and the fall apex: a tick that ends on the ground adds
    to the ground ticks and clears the air ticks, one in the air the other
    way round, and the apex follows the body up from its last ground. In
    water or on a ladder both stay clear, and the apex follows the body
    from the tick after it got there, which keeps a landing's apex
--]]

local function count(state: State, wasGrounded: boolean, wasMode: Mode)
	local mode: Mode = state.mode
	if mode == "Swim" or mode == "Ladder" then
		state.airTicks = 0
		state.groundTicks = 0

		if wasMode == mode then
			state.apex = state.position.y
		end
	elseif state.grounded then
		state.groundTicks += 1
		state.airTicks = 0

		-- The landing tick keeps its fall's apex for the landing's readers
		if wasGrounded then
			state.apex = state.position.y
		end
	else
		state.airTicks += 1
		state.groundTicks = 0
		state.apex = math.max(state.apex, state.position.y)
	end
end

--[[
    A walking body's tick: a rider's carry with its platform, depenetration,
    exact at every tenth command, while a platform's box presses into the
    body and when the caller asks, the water where it starts, the rules' cap
    and permits, posture and a mantle or a ladder to enter, then its mode's
    move at that mode's stance, the water where the move ends, the timers
    and the platform it then stands on. A mantle runs its path with no
    posture or entry. Gives back how far it sank when no spot was clear
--]]

function Walk.run(state: State, command: Command, world: World, exact: boolean?): number?
	local settings: Settings = world.settings
	local pressing: boolean = Platforms.carry(state, world)
	local stuck: number? = Collide.depenetrate(state, world, pressing or exact or command.number % EXACT_EVERY == 0)
	local standing: boolean = state.posture == "Stand"

	Scratch.surface = Swim.surface(state, world)
	local top: number? = Scratch.surface
	deep = top ~= nil and top - state.position.y > settings.crouchDepth

	-- A correction can resume right at the press, during the hold or on a slide
	if
		settings.slide
		and state.grounded
		and state.groundNormal == vector.zero
		and (state.strideTicks > 0 or state.mode == "Slide")
	then
		Collide.support(state, world)
	end

	local cap: number = rule(state, command, world)
	if state.mode ~= "Mantle" then
		pose(state, command, world)
		enter(state, command, world)
	end

	local mode: Mode = state.mode
	local sprinting: boolean = command.sprint and RuleAllow.sprint
	Scratch.jumping = command.pressed.jump and RuleAllow.jump
	local stance: number = settings.walk
	if mode == "Swim" then
		Scratch.swimRise = math.min(math.max(settings.swim, settings.swimSprint), cap)
		stance = settings.swim
		if sprinting then
			stance = settings.swimSprint
		end
	elseif mode == "Ladder" then
		stance = settings.ladder
		if sprinting then
			stance = settings.ladderSprint
		end
	elseif state.posture ~= "Stand" then
		stance = settings.crouch
		Stride.hold(state, world, command, standing, cap)
		if standing and state.strideTicks > 0 then
			-- At zero clearance a new hull's rounded center can sit inside the floor and miss its first ground cast
			stuck = Collide.depenetrate(state, world, true) or stuck
			if stuck then
				state.strideTicks = 0
			end
		end
	elseif sprinting then
		stance = Stride.sprint(state, world, cap)
	else
		state.strideTicks = 0
	end

	Scratch.speed = math.min(stance, cap)
	Scratch.targetX = (Scratch.moveRight * Scratch.cosine - Scratch.moveForward * Scratch.sine) * Scratch.speed
	Scratch.targetZ = -(Scratch.moveRight * Scratch.sine + Scratch.moveForward * Scratch.cosine) * Scratch.speed
	state.sprint = sprinting and state.posture == "Stand"
	state.aim = command.aim

	local run: Run? = MODES[mode]
	if not run then
		error(`The step has no mode {mode}`)
	end

	local wasGrounded: boolean = state.grounded
	run(state, command, world)

	Scratch.surface = Swim.surface(state, world)
	wade(state, world)

	Stride.finish(state, world)
	count(state, wasGrounded, mode)
	Platforms.board(state, world)

	return stuck
end

return Walk
