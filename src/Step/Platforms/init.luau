--[[
    Moving platforms in the step: registering one on a world, its calls,
    where its path puts it on a tick, and a rider's carry and boarding
--]]

--!strict
--!native
local Boxes = require(script.Boxes)
local Constants = require(script.Parent.Parent.Constants)
local Engine = require(script.Parent.Engine)
local Hulls = require(script.Parent.Hulls)
local Math = require(script.Parent.Math)
local Sequence = require(script.Parent.Parent.Codec.Sequence)
local State = require(script.Parent.State)

local MAX_PLATFORMS: number = Constants.MAX_PLATFORMS
local SKINS: number = Constants.SKINS -- How far under the feet a box's top may sit to board it
local WRAP: number = Constants.U16_VALUES -- The ticks a u16 holds, which world.tick wraps in
local NONE: number = math.huge -- An entry's tick before its position is first found, which no tick reaches

type Platform = State.Platform
type PlatformBox = State.PlatformBox
type PlatformEntry = State.PlatformEntry
type Settings = State.Settings
type State = State.State
type World = State.World

local Platforms = {}

--[[
    The world's tick unwrapped against its clock, the tick a platform's
    path is evaluated at
--]]

function Platforms.tick(world: World): number
	local clock: number = world.clock

	return clock + Sequence.difference(world.tick, clock % WRAP)
end

-- A Vector3 a game gave, as the step's vector, erroring naming what it was when it is no finite Vector3
local function crossed(value: Vector3, what: string): vector
	if typeof(value) ~= "Vector3" then
		error(`{what} must be a Vector3, and got a {typeof(value)}`)
	end

	local x: number, y: number, z: number = value.X, value.Y, value.Z
	if not (x - x == 0 and y - y == 0 and z - z == 0) then
		error(`{what} must be finite, and got {value}`)
	end

	return Engine.toVector(value)
end

--[[
    Registers a platform on a world, its boxes turned into the step's numbers
    once, and gives back the closure that removes it, harmless twice. The
    first platform wraps the world's casts and the last one out puts them
    back. Refuses an id that is no whole number from 1 to MAX_PLATFORMS or
    that another holds, no boxes, a box with no positive, finite size and a
    path that is no function
--]]

function Platforms.add(world: World, platform: Platform): () -> ()
	if type(platform) ~= "table" then
		error(`A platform must be a table, and got a {typeof(platform)}`)
	end

	local id: number = platform.id
	if type(id) ~= "number" or id % 1 ~= 0 or id < 1 or id > MAX_PLATFORMS then
		error(`A platform's id must be a whole number from 1 to {MAX_PLATFORMS}, and got {id}`)
	elseif world.platforms[id] ~= nil then
		error(`A platform with the id {id} is already registered`)
	end

	local path: (tick: number, calledAt: number?) -> Vector3 = platform.path
	if type(path) ~= "function" then
		error(`Platform {id}'s path must be a function, and got a {typeof(path)}`)
	end

	local given: { { center: Vector3, size: Vector3 } } = platform.boxes
	if type(given) ~= "table" or #given == 0 then
		error(`Platform {id} needs a list of at least one box, and got {given}`)
	end

	local boxes: { PlatformBox } = {}
	for index: number = 1, #given do
		local box: { center: Vector3, size: Vector3 } = given[index]
		if type(box) ~= "table" then
			error(`Platform {id}'s box {index} must be a table of its center and size, and got a {typeof(box)}`)
		end

		local center: vector = crossed(box.center, `Platform {id}'s box {index}'s center`)
		local size: vector = crossed(box.size, `Platform {id}'s box {index}'s size`)
		if not (size.x > 0 and size.y > 0 and size.z > 0) then
			error(`Platform {id}'s box {index} needs a size above 0 on every axis, and got {box.size}`)
		end

		table.insert(boxes, { center = center, half = size / 2 })
	end

	local entry: PlatformEntry = {
		id = id,
		calledAt = nil,
		calledBefore = nil,
		_path = path,
		_boxes = boxes,
		_tick = NONE,
		_position = vector.zero,
		_under = world.collision,
		_casts = world.collision,
	}

	-- Every platform of a world shares the one wrapper the first installed
	local _, other: PlatformEntry? = next(world.platforms)
	if other then
		entry._under = other._under
		entry._casts = other._casts
	else
		entry._casts = Boxes.wrap(world, entry._under, Platforms.tick)
		world.collision = entry._casts
	end

	world.platforms[id] = entry

	return function ()
		if world.platforms[id] ~= entry then
			return
		end

		world.platforms[id] = nil

		-- Unless other code has swapped in casts of its own since
		if next(world.platforms) == nil and world.collision == entry._casts then
			world.collision = entry._under
		end
	end
end

--[[
    Calls a platform on a tick, unwrapped: its path runs from the latest
    call on the ticks from it on, and from the call before it on the ticks
    before that. A call between the two it keeps replaces the older
--]]

function Platforms.call(world: World, id: number, tick: number)
	local entry: PlatformEntry? = world.platforms[id]
	if not entry then
		error(`No platform with the id {id} is registered to call`)
	elseif type(tick) ~= "number" or tick % 1 ~= 0 then
		error(`Platform {id}'s call needs a whole tick, and got {tick}`)
	end

	local latest: number? = entry.calledAt
	if latest == nil or tick > latest then
		entry.calledBefore = latest
		entry.calledAt = tick
	elseif tick < latest then
		local before: number? = entry.calledBefore
		if before == nil or tick > before then
			entry.calledBefore = tick
		end
	end

	-- What it keeps may now run from another call
	entry._tick = NONE
end

--[[
    Where a platform stands on an unwrapped tick: on the 1/512 quantum at a
    whole tick, and between the two whole ticks around a fraction through
    Math.lerp. Nil for an id no platform holds
--]]

function Platforms.at(world: World, id: number, tick: number): vector?
	local entry: PlatformEntry? = world.platforms[id]
	if not entry then
		return nil
	elseif type(tick) ~= "number" or tick - tick ~= 0 then
		error(`Platform {id}'s place needs a finite tick, and got {tick}`)
	end

	local whole: number = math.floor(tick)
	local from: vector = Boxes.placeOn(entry, whole)
	local share: number = tick - whole
	if share == 0 then
		return from
	end

	local to: vector = Boxes.placeOn(entry, whole + 1)

	return vector.create(Math.lerp(from.x, to.x, share), Math.lerp(from.y, to.y, share), Math.lerp(from.z, to.z, share))
end

--[[
    A rider's carry, before its walk: by its platform's move since the last
    tick. Blocked, it stops where the sweep did, off the platform with the
    platform's velocity, and a rider whose platform is gone is dropped.
    Gives back whether any platform's box then presses into the body, which
    the walk's depenetration then checks exactly
--]]

function Platforms.carry(state: State, world: World): boolean
	if next(world.platforms) == nil then
		state.platform = 0

		return false
	end

	local tick: number = Platforms.tick(world)
	local id: number = state.platform
	if id ~= 0 then
		local entry: PlatformEntry? = world.platforms[id]

		if not entry then
			state.platform = 0
		else
			local move: vector = Boxes.place(entry, tick) - Boxes.placeOn(entry, tick - 1)
			if move ~= vector.zero and not Boxes.sweep(state, world, tick, entry, move) then
				state.platform = 0
				state.velocity += move / world.delta
			end
		end
	end

	local settings: Settings = world.settings
	local half: number = Hulls.height(state, settings) / 2
	local feet: vector = state.position
	local center: vector = vector.create(feet.x, feet.y + half, feet.z)

	return Boxes.inside(world, tick, center, vector.create(settings.radius, half, settings.radius))
end

--[[
    The platform a grounded body stands on after its walk: the one whose box
    top is highest within two skins under its feet and under its footprint,
    the lower id on a tie, else none. A rider's velocity is its platform's,
    so leaving one adds that platform's velocity and boarding one takes it
--]]

function Platforms.board(state: State, world: World)
	if next(world.platforms) == nil then
		return
	end

	local tick: number = Platforms.tick(world)
	local feet: vector = state.position
	local radius: number = world.settings.radius
	local boarded: number = 0
	local highest: number = -math.huge

	if state.grounded then
		for id: number, entry: PlatformEntry in world.platforms do
			local position: vector = Boxes.place(entry, tick)

			for _, box: PlatformBox in entry._boxes do
				local center: vector = position + box.center
				local half: vector = box.half
				local top: number = center.y + half.y
				local below: number = feet.y - top
				local under: boolean = math.abs(center.x - feet.x) < half.x + radius
					and math.abs(center.z - feet.z) < half.z + radius

				if under and below >= 0 and below <= SKINS and (top > highest or (top == highest and id < boarded)) then
					boarded = id
					highest = top
				end
			end
		end
	end

	local was: number = state.platform
	if boarded == was then
		return
	end

	local left: PlatformEntry? = world.platforms[was]
	if left then
		state.velocity += Boxes.velocityOf(left, tick, world.delta)
	end

	local onto: PlatformEntry? = world.platforms[boarded]
	if onto then
		state.velocity -= Boxes.velocityOf(onto, tick, world.delta)
	end

	state.platform = boarded
end

return Platforms
