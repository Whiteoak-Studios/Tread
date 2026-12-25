--[[
    How each anti-ESP test's rays are cast: on the casts start hands in, to
    the first open one, or with verdict memory's kept answer and the box it
    tests ahead of the engine
--]]

--!strict
--!native
local Boxes = require(script.Parent.Parent.Boxes)
local Config = require(script.Parent.Parent.Parent.Config)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Heightfield = require(script.Parent.Heightfield)
local Rays = require(script.Parent.Rays)
local Schedule = require(script.Parent.Schedule)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.AntiEsp)

local SLOTS: number = Constants.SLOTS
local NONE: number = Store.NONE
local BOX_BYTES: number = Boxes.BOX_BYTES -- A kept box's
local BOX_GROWTH: number = 2 -- How many times larger the kept boxes' buffer grows once a pair's box passes its end

type Blocked = Types.Blocked
type Keeps = Types.Keeps
type Met = Types.Met
type Posture = State.Posture
type Query = Types.Query
type Sight = Types.Sight
type Standings = Types.Standings
type State = State.State
type World = State.World

local Sights: { Sight } = Store.sights
local PairSights: { number } = Store.pairSights
local PairSlots: { number } = Store.pairSlots
local Origins: { vector } = Store.origins
local Ends: { vector } = Store.ends
local Kept: Keeps = Store.kept

local Terrain: ((vector, vector) -> boolean?)? = nil
local Blocked: Blocked = function (_: vector, _: vector): boolean
	error("AntiEsp casts no ray until AntiEsp.start hands it blocked")
end

-- The same test giving what a ray met, which verdict memory asks of only a ray whose hit it may keep as a box
local Occluder: Query = Blocked

-- Each slot's target as verdict memory's last test of it saw it
local Standing: Standings =
	{ stamps = table.create(SLOTS, 0), positions = {}, velocities = {}, postures = {}, swims = {} }

local see: (sight: Sight, world: World) -> () = Rays.see
local aimRays: (eye: vector, drift: vector, lookAhead: number, target: State) -> number = Rays.aimRays
local settle: (pair: number, open: boolean, now: number) -> () = Schedule.settle

local Casts = {}

--[[
    Takes blocked, true when a ray from origin along direction meets an
    occluder, and occluder, what such a ray meets, its instance or true,
    nil or false for none, blocked's own answer when start had none
--]]

function Casts.start(blocked: Blocked, occluder: Query?, provider: Config.TerrainBlocked?)
	Terrain = provider and Heightfield.new(provider) or nil
	Blocked = blocked
	Occluder = occluder or blocked
end

-- Normalize a native miss to false. Only a failed heightfield query returns nil
local function castRay(origin: vector, direction: vector, native: Query): Met
	local query = Terrain
	if query then
		local blocked: boolean? = query(origin, direction)
		if blocked ~= false then
			return blocked
		end
	end

	Store.rays += 1
	return native(origin, direction) or false
end

-- Whether two vectors hold the same bits: equal, with each zero's sign the same, which one over it tells apart
local function same(a: vector, b: vector): boolean
	return a == b and 1 / a == 1 / b
end

-- Whether any of the first count rays of this test meets no occluder, casting none past the first open one
function Casts.anyOpen(count: number): boolean?
	for index: number = 1, count do
		local origin: vector = Origins[index]
		local hit: Met = castRay(origin, Ends[index] - origin, Blocked)

		if hit == nil then
			return nil
		elseif not hit then
			return true
		end
	end

	return false
end

--[[
    Whether a player target stands, bit for bit, as verdict memory's last
    test of its slot saw it, moving the slot's stamp on when its position,
    velocity, posture or swimming differ, and whether its velocity is
    exactly zero, the one case its rays' ends don't read its look-ahead
--]]

local function still(slot: number, target: State): boolean
	local index: number = slot + 1
	local position: vector = target.position
	local velocity: vector = target.velocity
	local posture: Posture = target.posture
	local swimming: boolean = target.mode == "Swim"

	if
		not same(position, Standing.positions[index])
		or not same(velocity, Standing.velocities[index])
		or posture ~= Standing.postures[index]
		or swimming ~= Standing.swims[index]
	then
		Standing.stamps[index] += 1
		Standing.positions[index] = position
		Standing.velocities[index] = velocity
		Standing.postures[index] = posture
		Standing.swims[index] = swimming
	end

	return velocity == vector.zero
end

-- Where a pair's kept box is, the boxes' buffer grown first when it doesn't reach it
local function room(pair: number): number
	local at: number = (pair - 1) * BOX_BYTES
	local boxes: buffer = Kept.boxes

	if at + BOX_BYTES > buffer.len(boxes) then
		local grown: buffer = buffer.create(math.max(at + BOX_BYTES, buffer.len(boxes) * BOX_GROWTH))
		buffer.copy(grown, 0, boxes)
		Kept.boxes = grown
	end

	return at
end

--[[
    Whether any of a player pair's first count rays meets no occluder, as
    anyOpen gives it, with verdict memory on: a ray that crosses the pair's
    kept box counts as blocked with no engine ray, and once every ray is
    blocked, the box of the Block part the first engine ray met is kept, so
    that ray alone asks the occluder what it met
--]]

local function recall(pair: number, count: number): boolean?
	local boxed: boolean = Kept.boxEpochs[pair] == Store.epoch
	local at: number = (pair - 1) * BOX_BYTES
	local first: Met = nil
	local cast: boolean = false

	for index: number = 1, count do
		local origin: vector = Origins[index]
		local finish: vector = Ends[index]

		if boxed and Boxes.crosses(Kept.boxes, at, origin, finish) then
			Store.boxRays += 1
		else
			local hit: Met = castRay(origin, finish - origin, cast and Blocked or Occluder)
			if hit == nil then
				return nil
			elseif not hit then
				return true
			elseif not cast then
				first = hit
				cast = true
			end
		end
	end

	local part: Part? = nil
	if typeof(first) == "Instance" then
		part = Boxes.blocker(first)
	end

	if part then
		local kept: number = room(pair)
		Boxes.writeBox(Kept.boxes, kept, part)
		Kept.boxEpochs[pair] = Store.epoch
	end

	return false
end

--[[
    Tests one due player pair with verdict memory on, giving whether its
    kept answer settled it. While its viewer's eye and drift, its target
    and the geometry epoch are as when its rays were last aimed, and its
    target has no velocity, that answer settles it with no ray cast.
    Otherwise its rays are aimed, those its kept box blocks counted with no
    engine ray, and the rest cast here
--]]

function Casts.remember(pair: number, world: World, now: number): boolean?
	local sight: Sight = Sights[PairSights[pair]]
	if sight.slice ~= Store.slice then
		see(sight, world)
	end

	local slot: number = PairSlots[pair]
	local target: State = Store.bodies[slot]
	local resting: boolean = still(slot, target)
	local standing: number = Standing.stamps[slot + 1]

	if
		Terrain == nil
		and resting
		and Kept.epochs[pair] == Store.epoch
		and Kept.sights[pair] == sight.stamp
		and Kept.slots[pair] == standing
	then
		Store.keptTests += 1
		settle(pair, Kept.opens[pair], now)

		return true
	end

	Kept.sights[pair] = sight.stamp
	Kept.slots[pair] = standing
	Kept.epochs[pair] = NONE

	local count: number = aimRays(sight.eye, sight.drift, sight.lookAhead, target)
	local open: boolean? = recall(pair, count)
	if open == nil then
		return nil
	end

	Kept.epochs[pair] = Store.epoch
	Kept.opens[pair] = open
	settle(pair, open, now)

	return false
end

return Casts
