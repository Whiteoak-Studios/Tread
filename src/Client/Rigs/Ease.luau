--[[
    The owner's drawn facing, which only its own world rig and first-person
    copy turn to, eased toward its state's facing so a fast turn draws
    smooth, while the facing every other reader takes stays as it is
--]]

--!strict
local Constants = require(script.Parent.Parent.Parent.Constants)
local Math = require(script.Parent.Parent.Parent.Step.Math)
local Sequence = require(script.Parent.Parent.Parent.Codec.Sequence)
local Types = require(script.Parent.Parent.Config.Types.Rigs)

local ANGLE_STEPS: number = Constants.ANGLE_STEPS
local YAW_STEPS: number = Constants.YAW_SCALE -- Steps a radian of facing, the units Sequence wraps
local OFF: number = 0 -- The ease's rate that draws the facing as it is

type Rigs = Types.Rigs
type Settings = Types.Settings

--[[
    With smoothing.turn above 0, the pool's eased facing moved toward the
    facing on the shortest arc by 1 - exp(-turn × dt) of the gap, dt the
    os.clock seconds since the owner's last pose, and otherwise, or at its
    first pose, the facing itself

    @ facing | the owner's state's facing, radians
--]]

return function (self: Rigs, facing: number): number
	local smoothing: index<Settings, "smoothing"> = self._settings.smoothing
	local turn: number = smoothing and smoothing.turn or OFF
	local now: number = os.clock()
	local eased: number? = self._eased
	if eased ~= nil and turn > OFF then
		local share: number = 1 - math.exp(-turn * (now - self._easedAt))
		local from: number = eased * YAW_STEPS
		local to: number = from + Sequence.difference(facing * YAW_STEPS, from)
		facing = (Math.lerp(from, to, share) % ANGLE_STEPS) / YAW_STEPS
	end

	self._eased = facing
	self._easedAt = now

	return facing
end
