--[[
    A local Studio check of the mounted heightfield on a small ridge. The
    contact query serves anti-ESP alone, with a separate collision control
    over the same lattice. Neither starts the spike's game
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

-- Studs in the dev scene. The two ridges run along Z on either side of a gap, one vertex wide along X
local CREST: number = 12
local RIDGE_X: number = 2
local GAP_Z: number = 2
local GAP_HALF: number = 4
local RIDGE_HALF: number = 24
local U16: number = 2 -- Bytes a stored height takes
local PROBE_LIFT: number = 8 -- Studs above and below the crest for the collision control
local PROBE_Z: number = 18

type Query = (Vector3, Vector3) -> boolean

-- A missing dependency refuses the opt-in build before any ray can run
local function child(parent: Instance, name: string): Instance
	local found: Instance? = parent:FindFirstChild(name)
	if not found then
		error(`The local terrain check needs {parent:GetFullName()}.{name}`)
	end

	return found
end

local function folder(parent: Instance, name: string): Folder
	local result: Folder = Instance.new("Folder")
	result.Name = name
	result.Parent = parent

	return result
end

--[[
    The optional modules name two configs at absolute paths. Only these
    two aliases live outside ServerStorage during require. The mount and
    the dev game's own Server hierarchy stay in place
--]]

local function modules(): (any, any, any, any)
	local shared: Instance = child(child(ServerStorage, "Terrain"), "Shared")
	local field: Instance = child(shared, "Heightfield")
	local config: Instance = child(shared, "Config")

	if ReplicatedStorage:FindFirstChild("Spike") then
		error("The local terrain check needs a free ReplicatedStorage.Spike")
	end

	local spike: Folder = Instance.new("Folder")
	spike.Name = "Spike"
	local settings: Folder = folder(spike, "Config")
	local types: Folder = folder(settings, "Types")
	child(config, "Heightfield"):Clone().Parent = settings
	child(child(config, "Types"), "Heightfield"):Clone().Parent = types
	spike.Parent = ReplicatedStorage

	-- The optional mount is absent from the public sourcemap
	local load: (ModuleScript) -> any = require
	local ok, heightfield, format, ray, cast = pcall(function ()
		return load(field :: ModuleScript),
			load(child(field, "Format") :: ModuleScript),
			load(child(field, "Ray") :: ModuleScript),
			load(child(field, "Cast") :: ModuleScript)
	end)
	spike:Destroy()
	if not ok then
		error(`The local heightfield failed to load: {heightfield}`)
	end

	return heightfield, format, ray, cast
end

--[[
    The whole field is fixed at its minimum except for the crest vertices.
    Build it before exposing a query so there are no partially loaded tiles
--]]

local function ridge(field: any, format: any)
	local column: number = (RIDGE_X - format.originX) / format.cell
	local gap: number = (GAP_Z - format.originZ) / format.cell
	assert(column % 1 == 0 and gap % 1 == 0, "The test ridge must line up with the mounted lattice")

	local layers: any = field:layers()
	local crest: number = format.toQuantum(CREST)
	local rock: number = format.idOf(Enum.Material.Rock)

	for row: number = 0, format.rows - 1 do
		local distance: number = math.abs(row - gap) * format.cell
		if distance > GAP_HALF and distance <= RIDGE_HALF then
			local index: number = row * format.columns + column
			buffer.writeu16(layers.heights, index * U16, crest)
			buffer.writeu8(layers.materials, index, rock)
		end
	end

	for tile: number = 1, #layers.tiles do
		layers.tiles[tile] = true
	end
end

--[[
    Build the visibility query for a local test only. A collision ray down
    onto the crest checks the collision wrapper independently, with no
    native parts in its include list. Movement still uses the native scene
--]]

return function (): Query
	if not RunService:IsStudio() or not RunService:IsServer() or game.GameId ~= 0 then
		error("The terrain ridge requires an isolated local Studio server")
	end

	local heightfield, format, ray, cast = modules()
	local field = heightfield.new()
	ridge(field, format)

	local collision = cast.new(field, {})
	local start: Vector3 = Vector3.new(RIDGE_X, CREST + PROBE_LIFT, PROBE_Z)
	local down: Vector3 = Vector3.new(0, -2 * PROBE_LIFT, 0)
	local hit = collision.ray(start, down)
	assert(hit and not hit.instance and hit.distance == PROBE_LIFT, "The private crest failed its collision control")

	return function (origin: Vector3, direction: Vector3): boolean
		-- The collision ray ignores a buried origin. Visibility includes both ends and a point query
		local x: number, y: number, z: number = origin.X, origin.Y, origin.Z
		local dx: number, dy: number, dz: number = direction.X, direction.Y, direction.Z
		return y <= field:heightAt(x, z)
			or y + dy <= field:heightAt(x + dx, z + dz)
			or ray(field, x, y, z, dx, dy, dz) ~= nil
	end
end
