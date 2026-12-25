--[[
    Explicit edits to the game's occluders. Mark the entire live set with a
    revision in constant time. A bounded walk finds the directed pairs due
    now. Repeated edits extend the walk without resetting its cursor.
--]]

--!strict
--!native
local Heaps = require(script.Parent.Heaps)
local Public = require(script.Parent.Parent.Parent.Types)
local Rays = require(script.Parent.Rays)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)

type Bounds = Public.OcclusionBounds
type World = State.World

local BATCH: number = 16 -- Candidates between clock reads
local MAX_SCAN: number = 512 -- Reserve the rest of the slice for existing queues and tests
local NONE: number = Store.NONE
local INF: vector = vector.create(math.huge, math.huge, math.huge)

local Low: vector = INF
local High: vector = -INF
local Cursor: number = 1
local Left: number = 0
local Limit: number = 0

local Cover = {}

-- Enclose the rotated footprint by its half diagonal, including a grazing segment.
local function footprint(box: Bounds?): (vector, vector)
	if box == nil then
		return INF, -INF
	end
	if type(box) ~= "table" or typeof(box.cframe) ~= "CFrame" or typeof(box.size) ~= "Vector3" then
		error("server:occlusionChanged expects each footprint to have a CFrame cframe and Vector3 size", 3)
	end

	local at: Vector3 = box.cframe.Position
	local center: vector = vector.create(at.X, at.Y, at.Z)
	local size: Vector3 = box.size
	local radius: number = size.Magnitude * 0.5
	if not (size.X > 0 and size.Y > 0 and size.Z > 0 and radius < math.huge and center - center == vector.zero) then
		error("server:occlusionChanged expects a finite center and finite positive size", 3)
	end

	local extent: vector = vector.create(radius, radius, radius)
	return center - extent, center + extent
end

function Cover.changed(oldBounds: Bounds?, newBounds: Bounds?)
	if not Store.started then
		error("server:occlusionChanged ran before the server started", 2)
	end

	local before: vector, beforeHigh: vector = footprint(oldBounds)
	local after: vector, afterHigh: vector = footprint(newBounds)

	-- No held mutation to replay. Until the release no slice can observe this revision.
	Store.authorization += 1
	Store.geometry += 1
	Store.epoch += 1
	if Left == 0 then
		Low = INF
		High = -INF
	end
	if oldBounds == nil and newBounds == nil then
		Low = -INF
		High = INF
	else
		Low = vector.min(Low, before, after)
		High = vector.max(High, beforeHigh, afterHigh)
	end

	Limit = Store.pairTop
	Left = Limit
end

function Cover.pending(): boolean
	return Left > 0
end

-- For a previous grant, an unknown footprint or a sleeper group, take the
-- conservative path. Otherwise include every real aim, widened end and lead.
local function affected(pair: number, world: World): boolean
	if Low == -INF or Store.pairLying[pair] or Store.pairVerdicts[pair] < Store.HIDDEN then
		return true
	end

	local count: number = Rays.aim(pair, world)
	local viewer = Store.sights[Store.pairSights[pair]]
	local own: number? = viewer.viewer.slot
	local body = if own then Store.bodies[own] else nil
	local low: vector = INF
	local high: vector = -INF
	if body then
		-- Include the viewer's own clearance sweep before the ray origins.
		local radius: number = world.settings.radius + world.settings.clearance + math.abs(body.eyeHeight)
		local padding: vector = vector.create(radius, radius, radius)
		low = body.position - padding
		high = body.position + padding
	end
	for index: number = 1, count do
		local origin: vector = Store.origins[index]
		local finish: vector = Store.ends[index]
		low = vector.min(low, origin, finish)
		high = vector.max(high, origin, finish)
	end

	return not (
		low.x > High.x
		or low.y > High.y
		or low.z > High.z
		or high.x < Low.x
		or high.y < Low.y
		or high.z < Low.z
	)
end

function Cover.schedule(world: World, deadline: number, clock: () -> number)
	for index: number = 1, math.min(Left, MAX_SCAN) do
		if (index - 1) % BATCH == 0 and clock() >= deadline then
			break
		end

		local pair: number = Cursor
		Cursor = pair % Limit + 1
		Left -= 1

		local sight: number = Store.pairSights[pair]
		if sight == NONE or Store.bodies[Store.pairSlots[pair]] == nil then
			continue
		end

		-- A valid immediate entry keeps its place even under a continuous edit stream.
		if
			Store.pairHeaped[pair] == NONE
			and Store.immediate[pair] ~= Store.pairStamps[pair]
			and affected(pair, world)
		then
			Heaps.schedule(pair, Store.nowQueue, Store.DUE_NOW)
			Store.immediate[pair] = Store.pairStamps[pair]
		end
	end
end

return Cover
