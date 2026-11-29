--[[
    G1's step time read from the build's real step: seeded walks of one body
    over the island copy's terrain on engine casts, Step.advance timed alone,
    between two calibrations, judging nothing and failing only unmeasured
--]]

--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")
local Packages = ReplicatedStorage.Packages

local Engine = require(Packages.Tread.Step.Engine)
local State = require(Packages.Tread.Step.State)

local Calibration = require(ServerScriptService.Server.Calibration)
local Fleet = require(ServerScriptService.Server.Bots.Fleet)
local G1 = require(ServerScriptService.Server.G1)
local Seeded = require(ServerScriptService.Server.Bots.Seeded)
local Shared = require(ReplicatedStorage.Shared.Dev.Config)

local Config: G1.Config = require(ServerScriptService.Server.Config.G1Walks)

local DEADLINE: number = Config.deadline
local CLEARANCE: number = Config.clearance
local CAST_LIMIT: number = 1024 -- Studs, the farthest an engine Blockcast reaches
local CONTENT: string = "TestContent" -- The folder whose attributes give the island's box
local LOW: string = "IslandMin"
local HIGH: string = "IslandMax"

type Collision = State.Collision

--[[
    The island's box from the test content's attributes, or why there is
    none to walk: both missing or no Vector3, a corner not under the other
    on every axis, or a drop from over its top too long for one cast
--]]

local function island(): (Vector3?, Vector3?, string?)
	local content: Instance? = Workspace:FindFirstChild(CONTENT)
	local low: any = content and content:GetAttribute(LOW)
	local high: any = content and content:GetAttribute(HIGH)

	if typeof(low) ~= "Vector3" or typeof(high) ~= "Vector3" then
		return nil, nil, `Workspace.{CONTENT} carries no {LOW} and {HIGH} Vector3 attributes, so there is no island box`
	elseif not (low.X < high.X and low.Y < high.Y and low.Z < high.Z) then
		return nil, nil, `Workspace.{CONTENT}'s {LOW} {low} is not under its {HIGH} {high} on every axis`
	end

	local span: number = high.Y - low.Y + 2 * CLEARANCE
	if span > CAST_LIMIT then
		return nil, nil, `the drop from over the island to under it is {span} studs, past one cast's {CAST_LIMIT}`
	end

	return low, high, nil
end

return function (): (boolean, string | nil)
	if #Fleet.entries() > 0 then
		return false, `another run's {#Fleet.entries()} bots are still on the server`
	end

	local cells: number = Workspace.Terrain:CountCells()
	if cells == 0 then
		return false, "Workspace.Terrain holds no cells, so there is no island to walk"
	end

	local low: Vector3?, high: Vector3?, refusal: string? = island()
	if not low or not high then
		return false, refusal
	end

	local started: number = os.clock()
	local calibrated: boolean, before: string = Calibration.run()
	if not calibrated then
		return false, `the calibration before the walks failed: {before}`
	end

	local collision: Collision = Engine.casts({ include = { Workspace.Terrain } })
	local generator: Seeded.Seeded = Seeded.new(Config.seed)
	local deadline: number = os.clock() + DEADLINE
	local heartbeats: number = 0

	local context: G1.Context = {
		shared = Shared,
		collision = collision,
		config = Config,
		low = Engine.toVector(low),
		high = Engine.toVector(high),

		draws = function (): number
			return generator:next()
		end,

		clock = os.clock,

		-- One Heartbeat, past which the walks fail once their deadline has passed
		pause = function ()
			RunService.Heartbeat:Wait()
			heartbeats += 1

			if os.clock() > deadline then
				error(`the walks had not finished within {DEADLINE} s`, 0)
			end
		end,
	}

	local figures: G1.Figures = G1.figures()
	local ran: boolean, failure: any = pcall(G1.run, context, figures)

	-- The overlap probe's camera goes whatever the walks did
	collision.destroy()

	local _: boolean, after: string = Calibration.run()
	local report: G1.Report = {
		studio = RunService:IsStudio(),
		version = game.PlaceVersion,
		job = game.JobId,
		players = #Players:GetPlayers(),
		cells = cells,
		before = before,
		after = after,
		seconds = os.clock() - started,
		heartbeats = heartbeats,
	}

	for _, line: string in G1.lines(figures, context, report) do
		print(line)
	end

	if not ran then
		return false, `the walks stopped after {figures.started} walks: {failure}`
	end

	return true, nil
end
