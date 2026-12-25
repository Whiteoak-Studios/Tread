--[[
    Two ordinary player bots for the local practice course. One crosses
    behind the sight wall and waits out the visibility hold. The second
    runs the rear lane and turns back when someone blocks it
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")
local Tread = require(ReplicatedStorage.Packages.Tread)
local Fleet = require(ServerScriptService.Server.Bots.Fleet)
local Programs = require(ServerScriptService.Server.Bots.Programs)

local REACHED: number = 1.25 -- Studs, including the last command still in flight
local END_WAIT: number = 0.45 -- Seconds
local HIDDEN_WAIT: number = 4 -- Seconds behind the wall
local COVER: number = 33 -- Studs on either side of the wall's center
local RUN: number = 42 -- Studs in either direction from the lane's center

type Command = Tread.Command

-- The next waypoint after a timeout lets the runner reverse when the player holds their ground.
local function shuttle(center: Vector3, sprint: boolean, rate: number): Programs.Steer
	local stops: { number } = if sprint then { RUN, -RUN } else { 0, COVER, 0, -COVER }
	local index: number = 1
	local waiting: number? = nil
	local deadline: number? = nil
	local limit: number = rate * (if sprint then 6 else 7)

	return function (command: Command, tick: number, position: vector)
		local goal: number = stops[index]
		local dx: number = center.X + goal - position.x
		local dz: number = center.Z - position.z
		local start: number? = waiting
		local untilTick: number = deadline or tick + limit
		if start and tick >= start then
			index = index % #stops + 1
			waiting = nil
			deadline = nil
		elseif start then
			return
		elseif dx * dx + dz * dz <= REACHED * REACHED or tick >= untilTick then
			waiting = tick + math.round(rate * (if goal == 0 then HIDDEN_WAIT else END_WAIT))
		else
			deadline = untilTick
			command.yaw = math.atan2(-dx, -dz)
			command.forward = 1
			command.sprint = sprint
		end
	end
end

local function start(rate: number)
	if not RunService:IsStudio() then
		return
	end
	local content: Instance? = Workspace:FindFirstChild("TestContent")
	if not content then
		return
	end

	local cover: any = content:GetAttribute("PracticeCover")
	local run: any = content:GetAttribute("PracticeRun")
	if typeof(cover) ~= "Vector3" or typeof(run) ~= "Vector3" then
		return
	end

	Fleet.add({
		name = "Cover",
		group = "Practice",
		at = CFrame.new(cover - Vector3.new(COVER, 0, 0)),
		steer = shuttle(cover, false, rate),
		seed = 3413,
	})
	Fleet.add({
		name = "Runner",
		group = "Practice",
		at = CFrame.new(run - Vector3.new(RUN, 0, 0)),
		steer = shuttle(run, true, rate),
		seed = 1554,
	})
end

return start
