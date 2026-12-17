--[[
    Where a run lays its bodies out: the casts and overlaps the dev game's
    collision takes, a floor under each of a scenario's bare areas, and a
    body's seeded spawn point on the ground there
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Config = require(ServerScriptService.Server.Bots.Config)
local Game = require(ServerScriptService.Server.Game)
local Seeded = require(ServerScriptService.Server.Bots.Seeded)

local LIFT: number = require(ServerScriptService.Server.Bots.Config).spawn.lift
local TRIES: number = require(ServerScriptService.Server.Bots.Config).spawn.tries
local PROBE: number = require(ServerScriptService.Server.Bots.Config).spawn.probe
local THICKNESS: number = require(ServerScriptService.Server.Bots.Config).spawn.thickness
local TILE: number = require(ServerScriptService.Server.Bots.Config).spawn.tile
local SINK: number = require(ServerScriptService.Server.Bots.Config).spawn.sink
local MARGIN: number = require(ServerScriptService.Server.Bots.Config).spawn.margin
local SEED_BOUND: number = 2 ^ 31 - 2 -- The largest seed a bot's own generator is drawn
local APART: number = 16807 -- Scales a spawn's redraw seed off the stream every bot's own generator walks
local TURN: number = 2 * math.pi

-- Where an area is probed for ground: its center and its corners, as shares of its half width and half depth
local PROBES: { Vector2 } = { Vector2.zero, Vector2.new(-1, -1), Vector2.new(-1, 1), Vector2.new(1, -1), Vector2.one }

type Area = Config.Area
type Group = Config.Group
type Scenario = Config.Scenario

local Layout = {
	SEED_BOUND = SEED_BOUND,
}

-- An area moved by an offset, its size kept
function Layout.shifted(area: Area, offset: Vector3): Area
	return { center = area.center + offset, size = area.size }
end

-- What a cast meets in the dev game's collision, which Tread's own casts take too, colliding parts alone
function Layout.castParams(testContent: Instance): RaycastParams
	local params: RaycastParams = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { testContent, Workspace.Terrain }
	params.RespectCanCollide = true

	return params
end

-- What a spawn's hull is tested against in the dev game's collision, the test content's colliding parts alone
function Layout.overlapParams(testContent: Instance): OverlapParams
	local params: OverlapParams = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { testContent }
	params.RespectCanCollide = true

	return params
end

-- The ground's height under a point, cast down from PROBE above a height to as far below it, or nil over nothing
local function groundAt(x: number, z: number, height: number, params: RaycastParams): number?
	local origin: Vector3 = Vector3.new(x, height + PROBE, z)
	local hit: RaycastResult? = Workspace:Raycast(origin, Vector3.new(0, -2 * PROBE, 0), params)
	if not hit then
		return nil
	end

	return hit.Position.Y
end

-- One area's floor, its top just under the area's height, in as few tiles edge to edge as a part's largest size allows
local function layFloor(area: Area, folder: Folder)
	local width: number = area.size.X + 2 * MARGIN
	local depth: number = area.size.Y + 2 * MARGIN
	local across: number = math.ceil(width / TILE)
	local deep: number = math.ceil(depth / TILE)
	local size: Vector3 = Vector3.new(width / across, THICKNESS, depth / deep)
	local first: Vector3 = area.center - Vector3.new((width - size.X) / 2, SINK + THICKNESS / 2, (depth - size.Z) / 2)

	for column: number = 0, across - 1 do
		for row: number = 0, deep - 1 do
			local floor: Part = Instance.new("Part")
			floor.Name = "Floor"
			floor.Anchored = true
			floor.CanCollide = true
			floor.CanQuery = true
			floor.CanTouch = false
			floor.Size = size
			floor.CFrame = CFrame.new(first + Vector3.new(column * size.X, 0, row * size.Z))
			floor.Parent = folder
		end
	end
end

--[[
    Lays a floor under each of a scenario's areas that has no ground at
    its center or a corner, reaching past its edges, as the A0 arm lays its
    own. Gives the folder and how many areas it floored
--]]

function Layout.layFloors(
	scenario: Scenario,
	offset: Vector3,
	testContent: Instance,
	params: RaycastParams
): (Folder, number)
	local folder: Folder = Instance.new("Folder")
	folder.Name = "Bots"
	folder.Parent = testContent

	local laid: { [Area]: boolean } = {}
	local floored: number = 0

	for _, group: Group in scenario.groups do
		for _, configured: Area? in { group.spawn, group.roam } do
			if not configured or laid[configured] then
				continue
			end

			laid[configured] = true

			local area: Area = Layout.shifted(configured, offset)
			local center: Vector3 = area.center
			local bare: boolean = false

			for _, share: Vector2 in PROBES do
				local x: number = center.X + share.X * area.size.X / 2
				local z: number = center.Z + share.Y * area.size.Y / 2
				if groundAt(x, z, center.Y, params) == nil then
					bare = true
				end
			end

			if bare then
				layFloor(area, folder)
				floored += 1
			end
		end
	end

	return folder, floored
end

--[[
    A seeded point of an area, on the ground there or at the area's height
    over nothing, facing a seeded way. Given a hull, it is drawn again while
    that hull standing there meets a part's bounds or a body, and the last
    of the configured tries is kept
--]]

function Layout.spawnPoint(
	area: Area,
	own: Seeded.Seeded,
	params: RaycastParams,
	hull: Vector3?,
	overlap: OverlapParams
): CFrame
	local server: Tread.Server = Game.get()
	local draws: Seeded.Seeded = own
	local at: CFrame = CFrame.identity

	for try: number = 1, TRIES do
		local x: number = area.center.X + draws:number(-area.size.X / 2, area.size.X / 2)
		local z: number = area.center.Z + draws:number(-area.size.Y / 2, area.size.Y / 2)
		local y: number = (groundAt(x, z, area.center.Y, params) or area.center.Y) + LIFT
		at = CFrame.new(x, y, z) * CFrame.Angles(0, draws:number(0, TURN), 0)

		if not hull then
			break
		end

		local center: CFrame = CFrame.new(x, y + hull.Y / 2, z)
		if not server:overlaps(center, hull) and #Workspace:GetPartBoundsInBox(center, hull, overlap) == 0 then
			break
		end

		-- A bot's own seed is the run generator's state, so its own next draws are later bots' spawns
		if try == 1 then
			draws = Seeded.new(own:integer(1, SEED_BOUND) * APART)
		end
	end

	return at
end

return Layout
