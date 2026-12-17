--[[
    A Slide bot landed where it was built, then sprinting along its inputs'
    yaw until it runs at the sprint, past the dev rules' jump cooldown from
    its build. Gives whether it got there
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Held = require(ServerScriptService.Server.Functions.Held)
local SpeedOf = require(ServerScriptService.Server.Scenarios.Staff.SpeedOf)
local Types = require(ServerScriptService.Server.Scenarios.Staff.Config.Types.Testbed)

local CLOSE: number = require(ServerScriptService.Server.Config.Slide).close
local READY: number = require(ServerScriptService.Server.Config.Slide).ready
local SETTLE: number = require(ServerScriptService.Server.Config.Slide).waits.settle
local SPRINT_WAIT: number = require(ServerScriptService.Server.Config.Slide).waits.sprint
local NAME: string = "Slide" -- The scenario whose bots this drives, as its waits name it

type Inputs = Types.Inputs

return function (
	testbed: Types.Testbed,
	shared: Tread.Shared,
	body: Tread.Character,
	inputs: Inputs,
	problems: { string }
): boolean
	local landed: boolean = Held(
		testbed:waitFor(`the {NAME} bot to land`, function (_: number): boolean
			return body:getState().grounded
		end, SETTLE),
		problems
	)

	if not landed or not Held(testbed:ticks(READY), problems) then
		return false
	end

	inputs.forward = 1
	inputs.sprint = true

	return Held(
		testbed:waitFor("the bot to reach the sprint", function (_: number): boolean
			return SpeedOf(body:getState()) >= shared.step.sprint - CLOSE
		end, SPRINT_WAIT),
		problems
	)
end
