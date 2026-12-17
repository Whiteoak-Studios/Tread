--[[
    The teleport scenario's real player, sent along the plaza and back, each
    through the engine's stream-around inside the timeout, then in place with
    a prestream hook whose Promise is held, so it lands on the timeout
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")
local Packages = ReplicatedStorage.Packages

local Promise: any = require(Packages.Promise)
local Tread = require(Packages.Tread)

local Across = require(ServerScriptService.Server.Functions.Across)
local Game = require(ServerScriptService.Server.Game)
local JudgeLanding = require(ServerScriptService.Server.Scenarios.Staff.JudgeLanding)
local Types = require(ServerScriptService.Server.Scenarios.Staff.Config.Types.Testbed)

local ALONG: number = require(ServerScriptService.Server.Config.Staff).teleport.along
local PROBE: number = require(ServerScriptService.Server.Config.Staff).teleport.probe
local LIFT: number = require(ServerScriptService.Server.Config.Staff).floor.lift

type Landing = Types.Landing
type Snapshot = Types.Snapshot
type Testbed = Types.Testbed

--[[
    Where the real player is sent along the plaza: its spawn area's longer
    axis, toward the area's middle, the destination's ground found by a cast
    down through the shared table's collision include, the facing kept
--]]

local function along(before: Snapshot, include: { Instance }): CFrame
	local testContent: Instance? = Workspace:FindFirstChild("TestContent")
	local cityBlock: Instance? = testContent and testContent:FindFirstChild("CityBlock")
	if not cityBlock then
		error("Workspace.TestContent.CityBlock is missing, so the plaza has no spawn area to move along")
	end

	local low: any = cityBlock:GetAttribute("SpawnAreaMin")
	local high: any = cityBlock:GetAttribute("SpawnAreaMax")
	if typeof(low) ~= "Vector3" or typeof(high) ~= "Vector3" then
		error(`{cityBlock:GetFullName()} has no SpawnAreaMin and SpawnAreaMax, so the plaza has no axis to move along`)
	end

	local span: Vector3 = high - low
	local middle: Vector3 = (low + high) / 2
	local axis: Vector3 = Vector3.zAxis
	if math.abs(span.X) >= math.abs(span.Z) then
		axis = Vector3.xAxis
	end

	local toward: number = (middle - before.root):Dot(axis) < 0 and -1 or 1
	local point: Vector3 = before.root + axis * toward * ALONG

	local params: RaycastParams = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = include
	params.RespectCanCollide = true
	params.IgnoreWater = true

	local hit: RaycastResult? =
		Workspace:Raycast(point + Vector3.new(0, PROBE, 0), Vector3.new(0, -(PROBE + PROBE), 0), params)
	if not hit then
		error(`no ground lies within {PROBE} studs of {point}, {ALONG} studs along the plaza`)
	end

	return CFrame.new(hit.Position + Vector3.new(0, LIFT, 0)) * CFrame.Angles(0, before.facing, 0)
end

return function (testbed: Testbed, problems: { string }, figures: { string }, seconds: number)
	local _: Tread.Server, shared: Tread.Shared, settings: Tread.ServerSettings = Game.get()
	local limit: number = math.ceil(settings.teleport.timeout * shared.rates.simulation)
	local include: { Instance }? = shared.collision.include

	local _: Player?, character: Tread.Character? = testbed:real()
	if not character then
		table.insert(problems, "no real player in the server has a character to teleport along the plaza")

		return
	elseif not include then
		table.insert(problems, "the shared table's collision has no include list to find the plaza's ground with")

		return
	end

	local body: Tread.Character = character
	local ground: { Instance } = include
	local found: Tread.State = body:getState()
	local home: CFrame = CFrame.new(found.root) * CFrame.Angles(0, found.facing, 0)

	-- Sent back where it stood unless the run brought it back itself
	local returned: boolean = true
	testbed:own(function ()
		if not returned then
			body:teleport(home)
		end
	end)

	-- One leg, landing through the engine's stream-around before the timeout's tick, giving whether it landed
	local function leg(name: string, destinations: (before: Snapshot) -> { CFrame }): boolean
		local went: boolean, result: any = testbed:teleport(body, destinations, seconds):await()
		if not went then
			table.insert(problems, `{name}: {result}`)

			return false
		end

		local landing: Landing = result
		JudgeLanding(name, landing, problems)

		local landed: number? = landing.landed
		if not landed then
			return false
		end

		local took: number = landed - landing.scheduled
		local moved: number = Across(landing.before.root, landing.at.Position)
		if took >= limit then
			table.insert(problems, `{name} took {took} ticks to land, the timeout's {limit} or more`)
		end

		table.insert(
			figures,
			string.format("%s, %.1f studs, landed in %d of the timeout's %d ticks", name, moved, took, limit)
		)

		return true
	end

	returned = false
	leg("the real player's move along the plaza", function (before: Snapshot): { CFrame }
		return { along(before, ground) }
	end)

	returned = leg("the real player's move back", function (_: Snapshot): { CFrame }
		return { home }
	end)

	-- Each leg waits on the engine's stream-around only while streaming is on
	table.insert(figures, `Workspace.StreamingEnabled {Workspace.StreamingEnabled}`)

	-- In place, with a prestream hook whose Promise is held until the landing, so the timeout sets it down
	local release: ((...any) -> ())? = nil
	local held: any = Promise.new(function (resolve: (...any) -> ())
		release = resolve
	end)

	settings.prestream = function (_: Player, _: CFrame): any
		return held
	end

	testbed:own(function ()
		settings.prestream = nil

		local free: ((...any) -> ())? = release
		if free then
			free()
		end
	end)

	local waited: boolean, result: any = testbed
		:teleport(body, function (_: Snapshot): { CFrame }
			return { home }
		end, seconds)
		:await()

	settings.prestream = nil
	local free: ((...any) -> ())? = release
	if free then
		free()
	end

	if not waited then
		table.insert(problems, `the teleport held by its prestream hook: {result}`)

		return
	end

	local landing: Landing = result
	local took: number = (landing.landed or 0) - landing.scheduled
	if not landing.landed or took ~= limit then
		table.insert(
			problems,
			`the teleport held by its prestream hook landed after {took} ticks, not the timeout's {limit}`
		)
	elseif landing.heard ~= 1 then
		table.insert(problems, `onTeleported heard the held teleport land {landing.heard} times, not once`)
	else
		table.insert(figures, `the teleport held by its hook landed on the timeout's tick, {took} after its call`)
	end
end
