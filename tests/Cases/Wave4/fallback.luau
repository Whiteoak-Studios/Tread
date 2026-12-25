--[[
    A terrain hit, unsupported geometry and uncertain opacity each
    require fresh casts. The explicit logical proxy predicate can name
    invisible walls, while a later edit cannot reuse their boxes.
--]]

--!strict
local roblox: any = require("@lune/roblox")
local Environment = require("../../Environment")
local Adaptive = require("../../Trials/Adaptive")

local BOXES: string = "src/Server/Boxes.luau"
local COUNT: number = 3

return function (): (boolean, string?)
	local trial = Adaptive.new(Environment.load(BOXES))
	local context: any =
		{ viewer = 1, viewerLife = 1, target = 2, targetLife = 1, revision = 0, aim = "Body", custom = false }
	local origins: { vector } = table.create(COUNT, vector.zero)
	local ends: { vector } = { vector.create(20, 0, 0), vector.create(20, 1, 0), vector.create(20, -1, 0) }
	local folder: any = roblox.Instance.new("Folder")
	local part: any = roblox.Instance.new("Part")
	part.CFrame = roblox.CFrame.new(10, 0, 0)
	part.Size = roblox.Vector3.new(1, 10, 10)
	part.Anchored = true
	part.CanQuery = true
	part.Transparency = 0
	part.Parent = folder

	local function challenge(hit: any, proofs: number)
		local count: number = 0
		local function query(_: vector, _: vector, inspect: boolean): any
			assert(inspect == (count == 0))
			count += 1
			return inspect and hit or true
		end
		local open: boolean?, metrics = trial:test("proof", context, origins, ends, COUNT, query)
		assert(open == false and metrics.proofs == proofs and count == COUNT - proofs)
		assert(metrics.fallbacks == count - 1)
	end

	challenge(part, 2)
	challenge(true, 0)
	for _, kind: string in { "Terrain", "MeshPart", "WedgePart" } do
		challenge(roblox.Instance.new(kind), 0)
	end
	part.Shape = roblox.Enum.PartType.Ball
	challenge(part, 0)
	part.Shape = roblox.Enum.PartType.Block
	part.Anchored = false
	challenge(part, 0)
	part.Anchored = true
	part.CanQuery = false
	challenge(part, 0)
	part.CanQuery = true
	part.Parent = nil
	challenge(part, 0)
	part.Parent = folder
	part.Transparency = 1
	challenge(part, 0)
	context.opaque = function (candidate: any): boolean
		return candidate.Parent == folder
	end
	challenge(part, 2)

	-- At its near face this point grazes the top inside the inset.
	ends[2] = vector.create(20, 10.52, 0)
	challenge(part, 1)

	-- A segment that stops just short of the wall needs a fresh query.
	ends[2] = vector.create(9.49, 0, 0)
	local function limited(_: vector, direction: vector, inspect: boolean): any
		return inspect and part or direction.x >= 9.5
	end
	local clear: boolean?, fallback = trial:test("proof", context, origins, ends, COUNT, limited)
	assert(clear and fallback.casts == 2 and fallback.clear == 2)
	ends[2] = vector.create(20, 0, 0)
	context.revision += 1
	local open: boolean?, fresh = trial:test("proof", context, origins, ends, COUNT, function ()
		return false
	end)
	assert(open and fresh.casts == 1 and fresh.proofs == 0)

	return true, nil
end
