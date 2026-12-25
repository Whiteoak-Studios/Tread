--[[
    The owner's body as drawn: placed between its last two predicted ticks
    by the clock's fraction with the visual error offset on top, its facing,
    eye and lean eased between them, and the u16 steps a facing rounds to
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Constants)
local Contacts = require(script.Parent.Contacts)
local Math = require(script.Parent.Parent.Parent.Step.Math)
local Sequence = require(script.Parent.Parent.Parent.Codec.Sequence)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)

local ANGLE_STEPS: number = Constants.ANGLE_STEPS
local TURN: number = Math.TURN -- Radians a turn, which a u16 angle counts in ANGLE_STEPS

type State = State.State

local Current: State = Store.current
local Previous: State = Store.previous
local Drawn: State = Store.drawn

local Draw = {}

--[[
    A u16 angle's steps for an angle in radians, which every realm rounds a
    facing to
--]]

function Draw.steps(angle: number): number
	return math.round(angle / TURN * ANGLE_STEPS) % ANGLE_STEPS
end

--[[
    The body's place between its last two predicted ticks by the clock's
    fraction, before the visual error offset
--]]

function Draw.place(): vector
	local from: vector, to: vector = Previous.position, Current.position

	return vector.create(
		Math.lerp(from.x, to.x, Store.clock),
		Math.lerp(from.y, to.y, Store.clock),
		Math.lerp(from.z, to.z, Store.clock)
	)
end

--[[
    The body as drawn: the newest predicted tick placed between it and the
    tick before by the clock's fraction, the visual error offset on top, its
    facing between the two on the shortest arc, and its eased eye and lean
    between them as well
--]]

function Draw.draw(): State
	local from: number = Draw.steps(Previous.facing)
	local turned: number = Math.lerp(from, from + Sequence.difference(Draw.steps(Current.facing), from), Store.clock)

	State.copy(Current, Drawn)
	Drawn.position = Draw.place() + Store.correction
	local run: Store.Run? = Store.running
	if run and #run.world.bodies > 0 then
		Drawn.position = Contacts.draw(run.world, Current, Drawn.position)
	end

	Drawn.facing = turned * TURN / ANGLE_STEPS
	Drawn.eyeHeight = Math.lerp(Previous.eyeHeight, Current.eyeHeight, Store.clock)
	Drawn.lean = Math.lerp(Previous.lean, Current.lean, Store.clock)

	return Drawn
end

return Draw
