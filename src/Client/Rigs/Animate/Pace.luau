--[[
    A track's pace: a gait's the body's speed over the stance speed the step
    picks for its state, so one plant is one stride at any speed, and every
    other track's 1
--]]

--!strict
--!native
local State = require(script.Parent.Parent.Parent.Parent.Step.State)

local AUTHORED: number = 1 -- The pace of a track that plays as it was authored

-- The gait tracks a pose paces, each true where the 3D speed paces it, as a swim's and a climb's do, and false where
-- the horizontal speed does
local PACED: { [string]: boolean } = {
	walk = false,
	sprint = false,
	crouchWalk = false,
	crawl = false,
	swim = true,
	climb = true,
}

type Settings = State.Settings
type State = State.State

--[[
    The stance speed is the step's own pick: a swim's and a ladder's their
    sprint speed while sprinting, any posture but Stand the crouch speed, a
    downed crawl's included, and a stand's its sprint or walk speed

    @ name | the track the state picks
    @ step | the step's settings, whose stance speeds are each above 0
--]]

return function (state: State, name: string, step: Settings): number
	local spatial: boolean? = PACED[name]
	if spatial == nil then
		return AUTHORED
	end

	local mode: string = state.mode
	local sprinting: boolean = state.sprint
	local stance: number = step.walk
	if mode == "Swim" then
		stance = sprinting and step.swimSprint or step.swim
	elseif mode == "Ladder" then
		stance = sprinting and step.ladderSprint or step.ladder
	elseif state.posture ~= "Stand" then
		stance = step.crouch
	elseif sprinting then
		stance = step.sprint
	end

	local velocity: vector = state.velocity
	local rise: number = spatial and velocity.y or 0

	return math.sqrt(velocity.x * velocity.x + rise * rise + velocity.z * velocity.z) / stance
end
