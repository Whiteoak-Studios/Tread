--[[
    LateRevealsHalves still prints the calibration after the run when it
    stops, and the stop fails nothing
--]]

--!strict
local Halves = require("../../Fixtures/DevLive/Halves")

local HALF: string = Halves.HALF
local STOPPED: string = Halves.STOPPED
local AFTER: string = Halves.AFTER

local runNamer: () -> (string, number?, boolean?, string?) -> string = Halves.runNamer
local mount: (Halves.Answer, (string, number?, boolean?, string?) -> string, boolean) -> Halves.Mounted = Halves.mount
local driving: Halves.Answer = Halves.driving
local drove: (half: string?) -> string = Halves.drove

type Mounted = Halves.Mounted

return function (): (boolean, string | nil)
	local runName: (string, number?, boolean?, string?) -> string = runNamer()
	local one: string = drove(HALF)

	-- A calibration after the run that stops still prints and fails nothing
	local stopping: Mounted = mount(driving, runName, false)
	local stoppedPassed: boolean, stoppedText: string? = stopping.scenario()
	local stoppedLast: string? = stopping.events[#stopping.events]
	if stoppedPassed ~= true or stoppedText ~= one then
		return false, `With the calibration after the run stopping, the run gave {stoppedPassed}, {stoppedText}`
	elseif stoppedLast ~= `{AFTER}{STOPPED}` then
		return false, `With the calibration after the run stopping, the run's last line read {stoppedLast}`
	end

	return true, nil
end
