--[[
    G8's load twice for the aim check: with anti-ESP's widened side points
    flipped on by name, then as the server booted, each half with its own
    probe and levers line, then the server's speed timed once more
--]]

--!strict
local ServerScriptService = game:GetService("ServerScriptService")

local Calibration = require(ServerScriptService.Server.Calibration)
local Config = require(ServerScriptService.Server.Bots.Config)
local Levers = require(ServerScriptService.Server.Bots.Levers)
local Reveals = require(ServerScriptService.Server.Reveals)
local Run = require(ServerScriptService.Server.Bots.Run)

local FULL: Config.Timing = require(ServerScriptService.Server.Config.Reveals).full
local SESSION: number = require(ServerScriptService.Server.Bots.Config).step.session -- Which a flip by name passes over
local LOAD: string = "G8"
local WIDENED: string = "widened" -- The half run with the levers below on
local BOOTED: string = "booted" -- The half run with every lever as the server booted
local SEPARATOR: string = "; " -- Between the halves' lines
local COMMA: string = ", " -- Between the refusals the levers gave

-- The levers the widened half turns on, each by its name, so anti-ESP pushes its side points out by the target's move
local ON: { string } = { "widenedAim" }

-- Adds every refusal of one list to another
local function addAll(refused: { string }, more: { string })
	table.move(more, 1, #more, #refused + 1, refused)
end

--[[
    One half under its name: the levers' line, then G8's load with the
    half's own probe, its always-sent samples left out given baseline
    false, and its views in process, giving whether it drove and cleaned up
    with its line, or a line saying it threw
--]]

local function runHalf(half: string, baseline: boolean?): (boolean, string)
	local name: string = Run.runName(LOAD, nil, nil, half)
	local ran: boolean, passed: any, line: any = pcall(function (): (boolean, string)
		print(`Bots {name} levers: {Levers.line()}`)

		local drove: boolean, text: string = Run.runWorkers(LOAD, FULL, false, Reveals.probe(name, baseline), half)

		return drove, text
	end)

	if not ran then
		return false, `Bots {name}: it threw: {passed}`
	end

	return passed == true, tostring(line)
end

--[[
    One half with the levers named set as on says, by name in that order:
    run unless a flip refused, then the levers put back whatever it did. It
    adds its lines and gives whether it drove and cleaned up, and whether
    every flip and restore took
--]]

local function flipped(
	half: string,
	on: boolean,
	levers: { string },
	baseline: boolean?,
	lines: { string }
): (boolean, boolean)
	local states: { [string]: boolean } = {}
	local refused: { string } = {}

	for _, lever: string in levers do
		local found: { [string]: boolean }, refusals: { string } = Levers.flip(SESSION, on, lever)
		addAll(refused, refusals)

		for name: string, state: boolean in found do
			states[name] = state
		end
	end

	local name: string = Run.runName(LOAD, nil, nil, half)
	local passed: boolean = false
	if #refused == 0 then
		local drove: boolean, line: string = runHalf(half, baseline)
		passed = drove
		table.insert(lines, line)
	else
		table.insert(lines, `Bots {name}: not run, since its levers refused`)
	end

	addAll(refused, Levers.restore(states))

	if #refused > 0 then
		table.insert(lines, `Bots {name}'s levers refused: {table.concat(refused, COMMA)}`)
	end

	return passed, #refused == 0
end

--[[
    Runs the widened half with its levers on and its always-sent samples
    left out, then the booted half only once every flip and restore took,
    then the server's calibration, which gates nothing. It passes only when
    both halves drove and cleaned up and every flip and restore took, and
    names each refusal and why a half didn't run
--]]

return function (): (boolean, string | nil)
	local lines: { string } = {}
	local widened: boolean, took: boolean = flipped(WIDENED, true, ON, false, lines)

	local booted: boolean = false
	if took then
		local drove: boolean, line: string = runHalf(BOOTED, nil)
		booted = drove
		table.insert(lines, line)
	else
		local name: string = Run.runName(LOAD, nil, nil, BOOTED)
		table.insert(lines, `Bots {name}: not run, since {Run.runName(LOAD, nil, nil, WIDENED)}'s levers refused`)
	end

	-- Whether it stopped or not, so a server that slowed over the halves shows beside each half's own calibration
	local _: boolean, calibration: string = Calibration.run()
	print(`Bots {LOAD} calibration after the halves: {calibration}`)

	return widened and took and booted, table.concat(lines, SEPARATOR)
end
