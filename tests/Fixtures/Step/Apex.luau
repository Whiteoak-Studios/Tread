--[[
    The band a sampled apex must fall in, for a launch at an upward speed
    under gravity whose every tick moves by the average of its speeds before
    and after that tick's gravity, through the step's quantizing
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Packages.Tread.Constants)

local QUANTUM: number = Constants.POSITION_QUANTUM
local VELOCITY_QUANTUM: number = Constants.VELOCITY_QUANTUM

local Apex = {}

--[[
    The lowest and the highest a launch's sampled apex may rise. Ticks that
    move by their average speed sample the continuous arc itself, so the
    highest sample sits at most an eighth of a tick of gravity under its
    peak, and a start off the quanta adds one quantum below. Each tick up to
    the apex rounds the position by half a quantum and the velocity by half
    its own, which every later tick then moves by, so both ends widen by
    those roundings over the ticks it rose

    @ launch | the upward speed at the launch, studs/s
    @ ticks | the ticks from the launch to the sampled apex, the launch's own included
--]]

function Apex.band(launch: number, gravity: number, delta: number, ticks: number): (number, number)
	local continuous: number = launch * launch / (2 * gravity)
	local rounding: number = ticks * QUANTUM / 2 + delta * VELOCITY_QUANTUM / 2 * ticks * (ticks + 1) / 2

	return continuous - gravity * delta * delta / 8 - QUANTUM - rounding, continuous + rounding
end

return Apex
