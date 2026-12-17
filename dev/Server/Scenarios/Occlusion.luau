--[[
    Builds occluders, a solid part and terrain far from the dev game's
    content, checks which rays block and keep a box, casts segments a kept
    box settles at Block parts, and removes them all
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")
local Packages = ReplicatedStorage.Packages

local Boxes = require(Packages.Tread.Server.Boxes)
local Engine = require(Packages.Tread.Step.Engine)
local State = require(Packages.Tread.Step.State)

local Anchored = require(ServerScriptService.Server.Functions.Anchored)
local BoxCheck = require(ServerScriptService.Server.BoxCheck)

local ORIGIN: Vector3 = require(ServerScriptService.Server.Config.Occlusion).origin
local SPACING: number = require(ServerScriptService.Server.Config.Occlusion).spacing
local REACH: number = require(ServerScriptService.Server.Config.Occlusion).reach
local BLOCK: Vector3 = require(ServerScriptService.Server.Config.Occlusion).block
local BALL: Vector3 = require(ServerScriptService.Server.Config.Occlusion).ball
local TURN: CFrame = require(ServerScriptService.Server.Config.Occlusion).turn
local TERRAIN: Vector3 = require(ServerScriptService.Server.Config.Occlusion).terrain
local HEARTBEAT_WAIT: number = require(ServerScriptService.Server.Config.Occlusion).heartbeat
local BOX_SEED: number = require(ServerScriptService.Server.Config.Occlusion).box.seed
local VOXEL: number = 4 -- The voxel size ReadVoxels and WriteVoxels take
local SEPARATOR: string = "; " -- Between the problems in one report

-- The lane each check's ray runs down
local OCCLUDER_LANE: number = 0
local CAMERA_LANE: number = 1
local SOLID_LANE: number = 2
local WATER_LANE: number = 3
local ROCK_LANE: number = 4
local TURNED_LANE: number = 5
local WEDGE_LANE: number = 6
local BALL_LANE: number = 7

--[[
    One ray's check: what its include list holds, its lane, whether it
    should be blocked, and whether what blocks it is a Block part whose box
    anti-ESP's verdict memory keeps
--]]

type Check = {
	name: string,
	include: { Instance },
	lane: number,
	blocked: boolean,
	boxed: boolean,
}

-- What a terrain block replaced, so it can be put back
type Saved = {
	region: Region3,
	materials: { { { Enum.Material } } },
	occupancies: { { { number } } },
}

--[[
    Where a lane's ray starts
--]]

local function start(lane: number): Vector3
	return ORIGIN + Vector3.new(lane * SPACING, 0, 0)
end

--[[
    The middle of a lane's reach, where its block sits
--]]

local function middle(lane: number): Vector3
	return start(lane) + Vector3.new(0, 0, REACH / 2)
end

--[[
    A part across a lane's ray, anchored and queryable, colliding or not
--]]

local function block(name: string, lane: number, canCollide: boolean, parent: Instance): Part
	local canQuery: boolean = true -- Anti-ESP's rays meet every part across a lane

	return Anchored(name, BLOCK, CFrame.new(middle(lane)), canCollide, canQuery, parent)
end

--[[
    Fills a terrain block across a lane's ray with a material, keeping what
    its voxels held before
--]]

local function fill(lane: number, material: Enum.Material): Saved
	local terrain: Terrain = Workspace.Terrain
	local center: Vector3 = middle(lane)
	local region: Region3 = Region3.new(center - TERRAIN / 2, center + TERRAIN / 2):ExpandToGrid(VOXEL)
	local materials: { { { Enum.Material } } }, occupancies: { { { number } } } = terrain:ReadVoxels(region, VOXEL)

	terrain:FillBlock(CFrame.new(center), TERRAIN, material)

	return { region = region, materials = materials, occupancies = occupancies }
end

--[[
    Waits for the next Heartbeat, up to HEARTBEAT_WAIT seconds, and gives
    whether one came. A terrain ray meets a FillBlock or a WriteVoxels only
    from the next Heartbeat, so one cast sooner meets the terrain as it was
--]]

local function heartbeat(): boolean
	local came: boolean = false
	local connection: RBXScriptConnection = RunService.Heartbeat:Once(function ()
		came = true
	end)

	local deadline: number = os.clock() + HEARTBEAT_WAIT
	while not came and os.clock() < deadline do
		task.wait()
	end

	connection:Disconnect() -- Already gone once it fired, and dropped here when it never did

	return came
end

--[[
    Whether a filled block's voxels hold again what they held before it was
    filled, read by index, since ReadVoxels' arrays also carry a Size field
--]]

local function restored(put: Saved): boolean
	local materials: { { { Enum.Material } } }, occupancies: { { { number } } } =
		Workspace.Terrain:ReadVoxels(put.region, VOXEL)

	for x: number = 1, #put.materials do
		for y: number = 1, #put.materials[x] do
			for z: number = 1, #put.materials[x][y] do
				if materials[x][y][z] ~= put.materials[x][y][z] or occupancies[x][y][z] ~= put.occupancies[x][y][z] then
					return false
				end
			end
		end
	end

	return true
end

return function (): (boolean, string | nil)
	local problems: { string } = {}
	local terrain: Terrain = Workspace.Terrain

	local root: Folder = Instance.new("Folder")
	root.Name = "Occlusion"

	-- The design's occluder folder, held under a Camera, which never replicates
	local holder: Camera = Instance.new("Camera")
	holder.Name = "OcclusionHolder"
	local held: Folder = Instance.new("Folder")
	held.Name = "Occluders"
	held.Parent = holder

	local occluders: Folder = Instance.new("Folder")
	occluders.Name = "Occluders"
	occluders.Parent = root

	local outside: Folder = Instance.new("Folder")
	outside.Name = "Outside"
	outside.Parent = root

	-- An occluder collides with nothing, so only anti-ESP's rays meet it, and the solid part collides
	local occluderCollides: boolean = false
	local solidCollides: boolean = true

	block("Occluder", OCCLUDER_LANE, occluderCollides, occluders)
	block("HeldOccluder", CAMERA_LANE, occluderCollides, held)
	block("Solid", SOLID_LANE, solidCollides, outside)

	-- Verdict memory keeps the box of a turned Block part, and none of a wedge's or a ball's
	local turned: Part = block("TurnedOccluder", TURNED_LANE, occluderCollides, occluders)
	turned.CFrame = CFrame.new(middle(TURNED_LANE)) * TURN

	local ball: Part = block("BallOccluder", BALL_LANE, occluderCollides, occluders)
	ball.Shape = Enum.PartType.Ball
	ball.Size = BALL

	local wedge: WedgePart = Instance.new("WedgePart")
	wedge.Name = "WedgeOccluder"
	wedge.Anchored = true
	wedge.CanCollide = false
	wedge.CanQuery = true
	wedge.CanTouch = false
	wedge.Size = BLOCK
	wedge.CFrame = CFrame.new(middle(WEDGE_LANE))
	wedge.Parent = occluders

	-- The box check's parts in a folder of their own, there from the same Heartbeat as every other lane's
	local checked: Folder = Instance.new("Folder")
	checked.Name = "OcclusionBoxes"
	local random: Random = Random.new(BOX_SEED)
	local boxed: { Part } = BoxCheck.parts(random, checked)

	root.Parent = Workspace
	holder.Parent = Workspace
	checked.Parent = Workspace

	local saved: { Saved } = {}
	local ran: boolean, failure: any = pcall(function ()
		table.insert(saved, fill(WATER_LANE, Enum.Material.Water))
		table.insert(saved, fill(ROCK_LANE, Enum.Material.Rock))

		if not heartbeat() then
			table.insert(problems, `no Heartbeat within {HEARTBEAT_WAIT} s of the terrain fills, so no ray was cast`)

			return
		end

		-- The water lane holds water, so its open result below is the water's and never an empty lane's
		local withWater: RaycastParams = RaycastParams.new()
		withWater.FilterType = Enum.RaycastFilterType.Include
		withWater.FilterDescendantsInstances = { terrain }
		withWater.IgnoreWater = false

		local wet: RaycastResult? = Workspace:Raycast(start(WATER_LANE), Vector3.new(0, 0, REACH), withWater)
		if not wet or wet.Material ~= Enum.Material.Water then
			table.insert(problems, "a ray down the water lane, water counted, met no terrain water")
		end

		local checks: { Check } = {
			{
				name = "a CanCollide-off occluder in the include list",
				include = { occluders },
				lane = OCCLUDER_LANE,
				blocked = true,
				boxed = true,
			},
			{
				name = "a CanCollide-off occluder held under a Camera",
				include = { held },
				lane = CAMERA_LANE,
				blocked = true,
				boxed = true,
			},
			{
				name = "a CanCollide-on part outside the include list",
				include = { occluders, held, terrain },
				lane = SOLID_LANE,
				blocked = false,
				boxed = false,
			},
			{
				name = "that part with its folder included",
				include = { outside },
				lane = SOLID_LANE,
				blocked = true,
				boxed = true,
			},
			{ name = "terrain water", include = { terrain }, lane = WATER_LANE, blocked = false, boxed = false },
			{ name = "solid terrain", include = { terrain }, lane = ROCK_LANE, blocked = true, boxed = false },
			{
				name = "a turned Block occluder",
				include = { occluders },
				lane = TURNED_LANE,
				blocked = true,
				boxed = true,
			},
			{ name = "a wedge occluder", include = { occluders }, lane = WEDGE_LANE, blocked = true, boxed = false },
			{ name = "a ball occluder", include = { occluders }, lane = BALL_LANE, blocked = true, boxed = false },
		}

		for _, check: Check in checks do
			local occluder: (origin: vector, direction: vector) -> Instance? = Engine.occluder(check.include)
			local blocked: (origin: vector, direction: vector) -> boolean = Engine.occlusion(check.include)
			local origin: vector = Engine.toVector(start(check.lane))
			local direction: vector = vector.create(0, 0, REACH)
			local met: Instance? = occluder(origin, direction)

			local part: Part? = nil
			if met ~= nil then
				part = Boxes.blocker(met)
			end

			if (met ~= nil) ~= check.blocked or blocked(origin, direction) ~= check.blocked then
				local expected: string = check.blocked and "blocked" or "open"
				table.insert(problems, `a ray through {check.name} was not {expected}, by occluder or occlusion`)
			elseif (part ~= nil) ~= check.boxed then
				local kept: string = check.boxed and "kept no box" or "kept a box"
				table.insert(problems, `a ray through {check.name} met {met} and {kept}`)
			end
		end

		-- The step's own casts respect CanCollide, so the same occluder never stops a body or its eye
		local casts: State.Collision = Engine.collision({ occluders })
		local through: State.Hit? = casts.ray(Engine.toVector(start(OCCLUDER_LANE)), vector.create(0, 0, REACH))
		casts.destroy()

		if through ~= nil then
			table.insert(problems, "the step's ray met the CanCollide-off occluder")
		end

		-- Every segment a kept box settles with no engine ray meets that box's part on the engine too
		BoxCheck.cast(random, boxed, { checked }, problems)
	end)

	if not ran then
		table.insert(problems, `the checks threw: {failure}`)
	end

	-- Everything it made goes, the terrain it filled put back as it was, whatever the checks did
	for _, put: Saved in saved do
		terrain:WriteVoxels(put.region, VOXEL, put.materials, put.occupancies)

		if not restored(put) then
			table.insert(problems, `the terrain at {put.region.CFrame.Position} was not put back as it was`)
		end
	end

	-- So the next scenario's rays never meet the terrain this one filled
	if not heartbeat() then
		table.insert(problems, `no Heartbeat within {HEARTBEAT_WAIT} s of the terrain being put back`)
	end

	root:Destroy()
	holder:Destroy()
	checked:Destroy()

	if
		Workspace:FindFirstChild("Occlusion")
		or Workspace:FindFirstChild("OcclusionHolder")
		or Workspace:FindFirstChild("OcclusionBoxes")
	then
		table.insert(problems, "a part or folder it made was left in Workspace")
	end

	if #problems > 0 then
		return false, table.concat(problems, SEPARATOR)
	end

	return true, nil
end
