--[[
    A moving sprint and the crouch hold it can earn. Standing and crouched
    progress share one timer because only one can run on any given tick
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Constants)
local Math = require(script.Parent.Math)
local Scratch = require(script.Parent.Scratch)
local State = require(script.Parent.State)

local QUANTUM: number = Constants.VELOCITY_QUANTUM -- Each horizontal component was rounded at the last tick

type Command = State.Command
type Settings = State.Settings
type Slide = State.Slide
type State = State.State
type World = State.World

local Stride = {}

-- The ground speed at the end of a moving sprint tick
local function ramp(world: World, ticks: number): number
	local settings: Settings = world.settings
	if ticks >= world.rampTicks then
		return settings.sprint
	end

	return Math.lerp(settings.walk, settings.sprint, ticks / world.rampTicks)
end

--[[
    A walkable incline can take speed from a level sprint. Its sweep
    removes a normal component, giving the body its upward speed. That
    component is at most the upward speed divided by the walkable limit.
    Use this bound for timing only. The actual ground normal can change
    when the feet round at a seam and is absent from OwnerState
--]]

local function slowed(state: State, minimum: number, walkable: number): boolean
	local velocity: vector = state.velocity
	local squared: number = velocity.x * velocity.x + velocity.z * velocity.z
	if velocity.y > 0 then
		-- Scale both sides instead of dividing, since walkable may be zero
		local rise: number = velocity.y * velocity.y
		squared = (squared + rise) * walkable * walkable + rise
		minimum *= walkable
	end

	return math.sqrt(squared) + QUANTUM < minimum
end

--[[
    A grounded sprint builds speed as the body moves. When a stick or a
    collision has kept it too slow to slide even at the same share of
    full sprint, a return to enough input starts a fresh run
--]]

function Stride.sprint(state: State, world: World, cap: number): number
	local settings: Settings = world.settings
	if state.mode ~= "Ground" or not state.grounded then
		state.strideTicks = 0

		return settings.sprint
	end

	local axes: number = Scratch.moveForward * Scratch.moveForward + Scratch.moveRight * Scratch.moveRight
	if axes == 0 or cap == 0 then
		state.strideTicks = 0

		return settings.walk
	end

	local ticks: number = state.sprint and state.strideTicks or 0
	local slide: Slide? = settings.slide
	if ticks > 0 and slide and settings.sprint > 0 then
		local fraction: number = slide.start / settings.sprint
		if
			axes >= fraction * fraction
			and cap >= slide.start
			and slowed(state, ramp(world, ticks) * fraction, settings.walkable)
		then
			ticks = 0
		end
	end

	state.strideTicks = ticks + 1

	return ramp(world, state.strideTicks)
end

--[[
    Only a fresh crouch press from a qualified sprint can start the hold.
    A release, another press, lost motion, a cap or a veto ends it, even
    when a low ceiling prevents standing back up
--]]

function Stride.hold(state: State, world: World, command: Command, standing: boolean, cap: number)
	local allow: State.Allow = Scratch.ruleAllow
	local slide: Slide? = world.settings.slide
	if
		not slide
		or not Scratch.slidable
		or not allow.slide
		or not allow.crouch
		or state.mode ~= "Ground"
		or state.posture ~= "Crouch"
		or not command.crouch
		or command.pressed.crouch ~= standing
		or command.pressed.sprint
		or Scratch.jumping
		or (Scratch.moveForward == 0 and Scratch.moveRight == 0)
		or cap < slide.start
	then
		state.strideTicks = 0

		return
	end

	local velocity: vector = state.velocity
	local speed: number = math.sqrt(velocity.x * velocity.x + velocity.z * velocity.z)
	if speed > cap + QUANTUM then
		state.strideTicks = 0

		return
	end

	state.strideTicks = standing and 1 or state.strideTicks + 1
end

--[[
    Only actual movement on the ground carries a timer into the next tick.
    Collision that took a hold below its start speed cancels it on the spot
--]]

function Stride.finish(state: State, world: World)
	if state.strideTicks == 0 then
		return
	end

	local velocity: vector = state.velocity
	local speed: number = velocity.x * velocity.x + velocity.z * velocity.z
	local slide: Slide? = world.settings.slide
	local lost: boolean = state.posture == "Crouch"
		and slide ~= nil
		and (Scratch.steep or state.groundNormal.y < world.slideNormal or speed < slide.start * slide.start)
	if
		state.mode ~= "Ground"
		or not state.grounded
		or state.groundNormal.y < world.settings.walkable
		or speed == 0
		or lost
	then
		state.strideTicks = 0
	end
end

return Stride
