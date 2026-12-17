--[[
    The platforms' boxes on a tick: where each platform's path puts it, the
    sweep and overlap tests against its boxes, the world's casts wrapped to
    meet them, and the sweep that carries a rider
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Constants)
local Hulls = require(script.Parent.Parent.Hulls)
local Math = require(script.Parent.Parent.Math)
local State = require(script.Parent.Parent.State)

local SKIN: number = Constants.SKIN
local QUANTUM: number = Constants.POSITION_QUANTUM
local SKINS: number = Constants.SKINS -- How far under the feet a rest finds a box's top
local MATERIAL: Enum.Material = Enum.Material.Plastic -- A platform hit's material

type Collision = State.Collision
type Hit = State.Hit
type PlatformBox = State.PlatformBox
type PlatformEntry = State.PlatformEntry
type Settings = State.Settings
type State = State.State
type World = State.World

local Boxes = {}

-- The nearest platform box the last meet found: its share of the move, its platform's id, 0 for none, the normal and
-- the box's top
local foundShare: number = math.huge
local foundId: number = 0
local foundNormal: vector = vector.zero
local foundTop: number = 0

-- The call a path runs from on a tick: the latest at or before it, else the one before that, nil before either
local function calledFor(entry: PlatformEntry, tick: number): number?
	local latest: number? = entry.calledAt
	if latest ~= nil and latest <= tick then
		return latest
	end

	local before: number? = entry.calledBefore
	if before ~= nil and before <= tick then
		return before
	end

	return nil
end

-- Where a platform's path puts it on a whole tick, on the 1/512 quantum
local function evaluate(entry: PlatformEntry, tick: number): vector
	local given: Vector3 = entry._path(tick, calledFor(entry, tick))
	if typeof(given) ~= "Vector3" then
		error(`Platform {entry.id}'s path must give a Vector3, and gave a {typeof(given)} on tick {tick}`)
	end

	-- A value less itself is 0 only when the value is finite
	local x: number, y: number, z: number = given.X, given.Y, given.Z
	if not (x - x == 0 and y - y == 0 and z - z == 0) then
		error(`Platform {entry.id}'s path must give a finite position, and gave {given} on tick {tick}`)
	end

	return vector.create(Math.quantize(x), Math.quantize(y), Math.quantize(z))
end

--[[
    Where a platform stands on the tick the step runs, kept on its entry so
    every cast that tick finds it once
--]]

local function place(entry: PlatformEntry, tick: number): vector
	if entry._tick ~= tick then
		entry._position = evaluate(entry, tick)
		entry._tick = tick
	end

	return entry._position
end

Boxes.place = place

--[[
    Where a platform stands on any whole tick, from what its entry keeps
    when that is the tick
--]]

local function placeOn(entry: PlatformEntry, tick: number): vector
	if entry._tick == tick then
		return entry._position
	end

	return evaluate(entry, tick)
end

Boxes.placeOn = placeOn

--[[
    A platform's velocity on a tick: its move since the tick before, a
    second's worth
--]]

function Boxes.velocityOf(entry: PlatformEntry, tick: number, delta: number): vector
	return (place(entry, tick) - placeOn(entry, tick - 1)) / delta
end

--[[
    Sweeps a box of half size half from center along direction against
    every platform's boxes on the tick but skip's, 0 skipping none, and
    keeps the nearest it enters: as an engine cast ignores a part it starts
    inside, a box it starts in is passed by. A tie goes to the lower id,
    and within a platform to its first box, so every realm finds the same
--]]

local function meet(world: World, tick: number, center: vector, half: vector, direction: vector, skip: number)
	foundShare = math.huge
	foundId = 0

	-- Whiteoak TODO: every cast tests every box of every platform; a grid of the boxes, rebuilt each tick, narrows it
	-- to the nearby ones once a game with many platforms shows what the walk costs
	for id: number, entry: PlatformEntry in world.platforms do
		if id ~= skip then
			local position: vector = place(entry, tick)

			for _, box: PlatformBox in entry._boxes do
				local gap: vector = position + box.center - center
				local extent: vector = box.half + half
				local enterX: number, exitX: number = Hulls.slab(gap.x, extent.x, direction.x)
				local enterY: number, exitY: number = Hulls.slab(gap.y, extent.y, direction.y)
				local enterZ: number, exitZ: number = Hulls.slab(gap.z, extent.z, direction.z)
				local enter: number = math.max(enterX, enterY, enterZ)
				local exit: number = math.min(exitX, exitY, exitZ)
				local nearer: boolean = enter < foundShare or (enter == foundShare and id < foundId)

				if enter >= 0 and enter < exit and enter <= 1 and nearer then
					foundShare = enter
					foundId = id
					foundTop = position.y + box.center.y + box.half.y

					-- The face it enters through, which faces against the move on the axis it enters last
					if enter == enterX then
						foundNormal = vector.create(-math.sign(direction.x), 0, 0)
					elseif enter == enterY then
						foundNormal = vector.create(0, -math.sign(direction.y), 0)
					else
						foundNormal = vector.create(0, 0, -math.sign(direction.z))
					end
				end
			end
		end
	end
end

--[[
    Whether a box of half size half at center overlaps any platform's box
    on the tick, touching counting as apart
--]]

local function inside(world: World, tick: number, center: vector, half: vector): boolean
	for _, entry: PlatformEntry in world.platforms do
		local position: vector = place(entry, tick)

		for _, box: PlatformBox in entry._boxes do
			local gap: vector = position + box.center - center
			local extent: vector = box.half + half

			if math.abs(gap.x) < extent.x and math.abs(gap.y) < extent.y and math.abs(gap.z) < extent.z then
				return true
			end
		end
	end

	return false
end

Boxes.inside = inside

--[[
    The world's casts wrapped so each query also meets the platforms' boxes
    where they stand on the tick it runs at, the nearer of the two answering,
    the casts' own hit on a tie. A platform hit is Plastic and names no
    instance, and the wrapper's own hit table is reused like any other

    @ tick | Platforms.tick, handed in since a sibling never requires its init
--]]

function Boxes.wrap(world: World, under: Collision, tick: (world: World) -> number): Collision
	local hit: Hit = {
		distance = 0,
		position = vector.zero,
		normal = vector.zero,
		material = MATERIAL,
		instance = nil,
	}

	-- The nearer of the casts' own hit and the last meet's, a box of half size half having moved from center
	local function nearer(found: Hit?, center: vector, half: vector, direction: vector): Hit?
		if foundId == 0 then
			return found
		end

		local length: number =
			math.sqrt(direction.x * direction.x + direction.y * direction.y + direction.z * direction.z)
		local distance: number = foundShare * length
		if found and found.distance <= distance then
			return found
		end

		hit.distance = distance
		hit.position = center + direction * foundShare - foundNormal * half
		hit.normal = foundNormal

		return hit
	end

	return {
		ray = function (origin: vector, direction: vector): Hit?
			local found: Hit? = under.ray(origin, direction)
			meet(world, tick(world), origin, vector.zero, direction, 0)

			return nearer(found, origin, vector.zero, direction)
		end,

		sweep = function (center: vector, size: vector, direction: vector): Hit?
			local found: Hit? = under.sweep(center, size, direction)
			local half: vector = size / 2
			meet(world, tick(world), center, half, direction, 0)

			return nearer(found, center, half, direction)
		end,

		-- The same plate the casts' own rest sweeps, down from the box's top to two skins under its bottom, which can
		-- only enter a platform's box through its top
		rest = function (center: vector, size: vector): number?
			local height: number? = under.rest(center, size)
			local top: number = center.y + size.y / 2
			local reach: number = size.y + SKINS
			local plate: vector = vector.create(size.x / 2, 0, size.z / 2)
			meet(world, tick(world), vector.create(center.x, top, center.z), plate, vector.create(0, -reach, 0), 0)

			if foundId ~= 0 and (height == nil or foundTop > height) then
				return foundTop
			end

			return height
		end,

		-- Swept as the cube around it, which meets a box's face where the sphere does and its edges a little early
		-- Whiteoak TODO: the cube meets a box's edge up to 0.41 radii early and its corner 0.73; an exact sweep of the
		-- rounded box, its faces then the capsules of its edges and the spheres of its corners, meets them where the
		-- sphere does, once a game's eye clearance near a platform's edge shows the gap
		sphere = function (center: vector, radius: number, direction: vector): Hit?
			local found: Hit? = under.sphere(center, radius, direction)
			local half: vector = vector.create(radius, radius, radius)
			meet(world, tick(world), center, half, direction, 0)

			return nearer(found, center, half, direction)
		end,

		overlap = function (center: vector, size: vector): boolean
			return inside(world, tick(world), center, size / 2) or under.overlap(center, size)
		end,

		destroy = function ()
			under.destroy()
		end,
	}
end

--[[
    Moves a rider by its platform's move, swept with a skin past it against
    the world's own casts and every other platform's boxes, and no hulls.
    Gives back whether it went the whole way, and when it did not, leaves
    it a skin short of what it met
--]]

function Boxes.sweep(state: State, world: World, tick: number, entry: PlatformEntry, move: vector): boolean
	local settings: Settings = world.settings
	local height: number = Hulls.height(state, settings)
	local width: number = settings.radius + settings.radius
	local feet: vector = state.position
	local center: vector = vector.create(feet.x, feet.y + height / 2, feet.z)
	local size: vector = vector.create(width, height, width)
	local length: number = math.sqrt(move.x * move.x + move.y * move.y + move.z * move.z)
	local direction: vector = move * ((length + SKIN) / length)

	-- The casts under the platforms' boxes, or whatever other code has swapped in since
	local casts: Collision = world.collision
	if casts == entry._casts then
		casts = entry._under
	end

	local nearest: number = math.huge
	local found: Hit? = casts.sweep(center, size, direction)
	if found then
		nearest = found.distance
	end

	meet(world, tick, center, size / 2, direction, entry.id)
	if foundId ~= 0 then
		nearest = math.min(nearest, foundShare * (length + SKIN))
	end

	-- Under a quantum short is rounding on a surface the move ends a skin from, as the floor a lift comes down to
	local travel: number = math.max(nearest - SKIN, 0)
	if travel >= length - QUANTUM then
		state.position = feet + move

		return true
	end

	state.position = feet + move * (travel / length)

	return false
end

return Boxes
