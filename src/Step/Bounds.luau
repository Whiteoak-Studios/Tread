--[[
    The limits of a body's motion, shared by authority and prediction.
    The play bound covers X and Z. Heights can use the full signed range
    of OwnerState, including its extra negative step.
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Constants)
local State = require(script.Parent.State)

local SIDE: number = Constants.PLAY_BOUND
local LOW: number = -Constants.POSITION_LIMIT
local HIGH: number = Constants.POSITION_LIMIT - Constants.POSITION_QUANTUM
local SLOW: number = -Constants.VELOCITY_LIMIT
local FAST: number = Constants.VELOCITY_LIMIT - Constants.VELOCITY_QUANTUM

type State = State.State

local Bounds = {}

-- Used before a body takes a slot or a teleport replaces another, and for every depenetration candidate.
local function inside(at: vector): boolean
	return math.abs(at.x) <= SIDE and math.abs(at.z) <= SIDE and at.y >= LOW and at.y <= HIGH
end
Bounds.inside = inside

function Bounds.refusal(member: string, at: vector): string
	return `{member} takes a finite position inside the {SIDE}-stud play bound on X and Z with Y from {LOW} to {HIGH}, not {at}`
end

-- A malformed calculation goes through the caller's step rollback. It is never a position at either boundary.
local function finite(value: vector): boolean
	return value.x - value.x == 0 and value.y - value.y == 0 and value.z - value.z == 0
end

--[[
    After rounding, stop only motion through a bound. A fall at the
    bottom remains airborne. This makes no landing or respawn decision
    for the game. The following overlap test checks the actual endpoint.
--]]

function Bounds.finish(state: State)
	local at: vector = state.position
	local v: vector = state.velocity
	if not inside(at) then
		if not finite(at) then
			error(`A step produced a nonfinite position {at}`)
		end

		local x: number = math.clamp(at.x, -SIDE, SIDE)
		local y: number = math.clamp(at.y, LOW, HIGH)
		local z: number = math.clamp(at.z, -SIDE, SIDE)
		state.position = vector.create(x, y, z)
		v = vector.create(if x == at.x then v.x else 0, if y == at.y then v.y else 0, if z == at.z then v.z else 0)
	end

	-- Boarding or leaving a platform combines two velocities even when each alone fits the wire.
	if not (v.x >= SLOW and v.x <= FAST and v.y >= SLOW and v.y <= FAST and v.z >= SLOW and v.z <= FAST) then
		if not finite(v) then
			error(`A step produced a nonfinite velocity {v}`)
		end

		v = vector.create(math.clamp(v.x, SLOW, FAST), math.clamp(v.y, SLOW, FAST), math.clamp(v.z, SLOW, FAST))
	end
	state.velocity = v

	-- A transient rise or snap can leave an invalid height even after the feet came back inside.
	if not (state.apex >= LOW and state.apex <= HIGH) then
		state.apex = state.position.y
	end
	if not (state.groundHeight >= LOW and state.groundHeight <= HIGH) then
		state.groundHeight = state.position.y
	end
end

return Bounds
