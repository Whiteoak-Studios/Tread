--[[
    LateRevealsHalves runs its booted half with every lever as the server
    started them and its own probe, the levers' line before it, then the
    calibration after the run, and leaves the levers as they started
--]]

--!strict
local Halves = require("../../Fixtures/DevLive/Halves")

local HALF: string = Halves.HALF
local BOOTED: string = Halves.BOOTED
local AFTER: string = Halves.AFTER
local CALIBRATION: string = Halves.CALIBRATION

local drove: (half: string?) -> string = Halves.drove
local wrongHalves: (mounted: Halves.Mounted) -> string? = Halves.wrongHalves

type Mounted = Halves.Mounted

return function (): (boolean, string | nil)
	local happy: Mounted = Halves.happy()

	-- The booted half with every lever as the server started them and its own probe, the levers' line before it,
	-- then the calibration after the run, and the levers as they started after
	local passed: boolean, text: string? = happy.scenario()
	local one: string = drove(HALF)
	local wrong: string? = wrongHalves(happy)
	if passed ~= true or text ~= one then
		return false, `The run gave {passed}, {text}`
	elseif #happy.asked ~= 1 then
		return false, `The run asked for {#happy.asked} halves`
	elseif wrong then
		return false, `The run's half read wrong: {wrong}`
	end

	local events: { string } = {
		`Bots {BOOTED} levers: {happy.started}`,
		`half {BOOTED}`,
		`{AFTER}{CALIBRATION}`,
	}

	if table.concat(happy.events, "\n") ~= table.concat(events, "\n") then
		return false, `The run printed and asked for:\n{table.concat(happy.events, "\n")}`
	end

	return true, nil
end
