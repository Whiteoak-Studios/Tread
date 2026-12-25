--[[
    The step's values for the tick being stepped: its look and move, its
    gravity, the water over the body, its landing and the rules' permits,
    which the step's files set and read so a step makes no table
--]]

--!strict
--!native
local State = require(script.Parent.State)

type Allow = State.Allow

local Scratch = {
	-- This tick's look and move, set before the mode's tick runs, which every mode reads
	sine = 0, -- Of the command's yaw
	cosine = 1,
	moveForward = 0, -- The move axes, no longer than 1 together
	moveRight = 0,
	speed = 0, -- The tick's speed, its mode's stance under the rules' cap
	swimRise = 0, -- A swimmer's speed toward the surface with jump held, under the same cap
	targetX = 0, -- The level velocity the move asks for, at the tick's speed
	targetZ = 0,
	jumping = false, -- Whether the press and the rules make this tick jump
	landed = 0, -- The speed this tick landed at, 0 for no landing that counted
	surface = nil :: number?, -- The water's surface over the body, where its tick starts and then where its move ends
	slidable = false, -- Whether Tread's own physics lets a crouch slide start this tick, before the rules
	steep = false, -- Whether the move the walk kept struck a steep opposing face
	gravity = 0, -- Studs/s², what the world gives the tick being stepped, set before anything reads it

	-- What the rules function permits, filled each tick so a step makes no table
	ruleAllow = { jump = false, sprint = false, crouch = false, stand = false, slide = false } :: Allow,
}

return Scratch
