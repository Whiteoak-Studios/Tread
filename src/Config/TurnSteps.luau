--[[
    The optional pair of idle turn clips. A pool keeps the two animation
    IDs and the angle in yaw steps from startup even when the game later
    replaces its settings or edits an Animation
--]]

--!strict
local Constants = require(script.Parent.Parent.Constants)
local Specs = require(script.Parent.Specs)
local Walk = require(script.Parent.Walk)

local DEFAULT: number = 45 -- Degrees per step for a pair with no angle
local FULL: number = 360 -- Degrees in the yaw circle

export type Settings = { read left: Animation, read right: Animation, read angle: number? }
export type Pair = { read left: string, read right: string, read threshold: number }

local TurnSteps = {}

-- Both the spec walk and an unset AnimationId may raise. Nothing from an invalid pair reaches a rig
local function checked(settings: Settings): Pair?
	Walk.check(Specs.TURN_STEPS, settings, "client.turnSteps")
	local left: string = settings.left.AnimationId
	local right: string = settings.right.AnimationId
	local threshold: number = math.round((settings.angle or DEFAULT) / FULL * Constants.ANGLE_STEPS)
	if left == right or not string.find(left, "%S") or not string.find(right, "%S") or threshold < 1 then
		return nil
	end

	return table.freeze({ left = left, right = right, threshold = threshold })
end

-- A missing or malformed pair always leaves the whole effect off
function TurnSteps.read(settings: Settings?): Pair?
	if settings == nil then
		return nil
	end

	local ok: boolean, result: any = pcall(checked, settings)
	return ok and result or nil
end

return TurnSteps
