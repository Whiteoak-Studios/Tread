--[[
    Boots an arm's server: lays its floors, records its Workspace settings,
    then runs its configured program once a player joins a live server, or
    in Studio each run a session asks for through its start attribute
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Bots = require(ServerScriptService.Arm.Bots)
local Bridge = require(ServerScriptService.Arm.Bridge)
local Config = require(ReplicatedStorage.Arm.Config)
local Program = require(ServerScriptService.Arm.Program)
local Settings = require(ServerScriptService.Arm.Settings)

local START_ATTRIBUTE: string = Config.startAttribute
local VERDICT: string = "Arm run" -- What each line this script prints for a session begins with

local floors: { string } = Bots.layFloors()
Settings.record()

if not RunService:IsStudio() then
	Program.all(floors)
	return
end

--[[
    Runs one run to its end on this thread and prints its verdict and line,
    which the report holds too
--]]

local function run(scenario: string, seed: number)
	local passed: boolean, line: string = Program.run(scenario, seed)
	print(`{VERDICT} {passed and "passed" or "failed"}: {line}`)
end

-- An execute_luau chunk's require builds fresh copies of every module, which never see the running game, so a session
-- in Studio starts a run by setting this script's start attribute, and it runs here in the game's own. Lives as long
-- as the server
script:GetAttributeChangedSignal(START_ATTRIBUTE):Connect(function ()
	local value: any = script:GetAttribute(START_ATTRIBUTE)
	if type(value) ~= "string" then
		return
	end

	script:SetAttribute(START_ATTRIBUTE, nil)

	local scenario: string?, seed: number? = Bridge.parse(value)
	if not scenario or not seed then
		print(`{VERDICT} refused: "{value}" is not a scenario and a whole-number seed, such as "S4 1"`)
		return
	end

	task.spawn(run, scenario, seed)
end)
