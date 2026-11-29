--[[
    G8's load as the server booted, in process, for the late reveals'
    timing: its levers line and its own probe, then the server's speed
    timed once more
--]]

--!strict
local ServerScriptService = game:GetService("ServerScriptService")

local Calibration = require(ServerScriptService.Server.Calibration)
local Config = require(ServerScriptService.Server.Bots.Config)
local Levers = require(ServerScriptService.Server.Bots.Levers)
local Reveals = require(ServerScriptService.Server.Reveals)
local Run = require(ServerScriptService.Server.Bots.Run)

local FULL: Config.Timing = require(ServerScriptService.Server.Config.Reveals).full
local LOAD: string = "G8"
local BOOTED: string = "booted" -- The half's name, run with every lever as the server booted

--[[
    One half under its name: the levers' line, then G8's load with the
    half's own probe and its views in process, giving whether it drove and
    cleaned up with its line, or a line saying it threw
--]]

local function runHalf(half: string): (boolean, string)
	local name: string = Run.runName(LOAD, nil, nil, half)
	local ran: boolean, passed: any, line: any = pcall(function (): (boolean, string)
		print(`Bots {name} levers: {Levers.line()}`)

		local drove: boolean, text: string = Run.runWorkers(LOAD, FULL, false, Reveals.probe(name), half)

		return drove, text
	end)

	if not ran then
		return false, `Bots {name}: it threw: {passed}`
	end

	return passed == true, tostring(line)
end

--[[
    Runs the booted half, then the server's calibration, which gates
    nothing. It passes only when the half drove and cleaned up
--]]

return function (): (boolean, string | nil)
	local passed: boolean, line: string = runHalf(BOOTED)

	-- Whether it stopped or not, so a server that slowed over the run shows beside the run's own calibration
	local _: boolean, calibration: string = Calibration.run()
	print(`Bots {LOAD} calibration after the run: {calibration}`)

	return passed, line
end
