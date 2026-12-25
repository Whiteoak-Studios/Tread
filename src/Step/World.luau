--[[
    The read-only world the step reads: the game's step settings, casts,
    water and rules, the time a tick covers, the ladders turned into numbers
    once, the gravity by tick, and the live players and NPCs each tick
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Constants)
local Engine = require(script.Parent.Engine)
local Hash = require(script.Parent.Parent.Codec.Hash)
local Math = require(script.Parent.Math)
local State = require(script.Parent.State)
local Timing = require(script.Parent.Config.Timing)

local LADDER_IDS: number = Constants.U16_VALUES -- The ids OwnerState's u16 ladder field holds, 0 among them meaning none
local F64_BYTES: number = 8
local BOX_NUMBERS: number = 15 -- A box's center, its three axes and its size, three numbers each
local DEGREES: number = Math.DEGREES -- Radians a degree of lean or slope

-- One box's numbers, which a ladder's id hashes, reused by every registration
local Scratch: buffer = buffer.create(BOX_NUMBERS * F64_BYTES)

type Box = State.Box
type Collision = State.Collision
type HitShapes = State.HitShapes
type Ladder = State.Ladder
type Posture = State.Posture
type Rules = State.Rules
type Settings = State.Settings
type Slide = State.Slide
type State = State.State
type Water = State.Water
type World = State.World

local World = {}

--[[
    A world for one realm's bodies, its time step from the shared table's
    simulation rate and its gravity the settings' own, with no ladders,
    platforms or live bodies yet. It holds each posture's waist and the full
    lean's sine and cosine, so the eye's lean shift needs no trigonometry

    @ rate | rates.simulation, ticks a second
    @ hitShapes | the shared table's, which the eye's lean tilts about; nil gives no lean shift
--]]

function World.new(
	settings: Settings,
	rate: number,
	collision: Collision,
	water: Water?,
	rules: Rules,
	isServer: boolean,
	hitShapes: HitShapes?
): World
	if not Math.positive(rate) then
		error(`A world's simulation rate must be a finite number above 0, and got {rate}`)
	elseif type(rules) ~= "function" then
		error(`A world's rules must be a function, and got a {typeof(rules)}`)
	end

	local slide: Slide? = settings.slide
	local slideNormal: number = settings.walkable
	if slide and slide.maxSlope then
		-- Round the cosine to a cast normal's precision so an incline exactly at the limit still qualifies
		local normal: vector = vector.create(0, Math.cos(slide.maxSlope * DEGREES), 0)
		slideNormal = math.max(slideNormal, normal.y)
	end

	local waists: { [Posture]: number } = {}
	if hitShapes then
		waists.Stand = hitShapes.Stand.waist
		waists.Crouch = hitShapes.Crouch.waist
		waists.Downed = hitShapes.Downed.waist
	end

	return {
		settings = settings,
		collision = collision,
		water = water,
		rules = rules,
		isServer = isServer,
		delta = 1 / rate,
		rampTicks = (settings.sprintRamp or Timing.sprintRamp) * rate,
		momentumTicks = slide and math.ceil((slide.momentum or Timing.momentum) * rate) or 0,
		holdTicks = slide and math.ceil((slide.hold or Timing.hold) * rate) or 0,
		slideNormal = slideNormal,
		slideFacing = math.sqrt(1 - slideNormal * slideNormal),
		tick = 0,
		hitShapes = hitShapes,
		waists = waists,
		leanSine = Math.sin(settings.lean * DEGREES),
		leanCosine = Math.cos(settings.lean * DEGREES),
		ladders = {},
		bodies = {},
		grid = nil,
		platforms = {},
		clock = 0,
		gravity = settings.gravity,
		gravityAt = nil,
		gravityBefore = settings.gravity,
	}
end

-- Writes a vector's numbers at the 1/512 quantum into the scratch buffer from offset, and gives the next offset
local function put(value: vector, offset: number): number
	-- Adding 0 turns a -0 into 0, so the sign of a zero never gives two realms two ids
	buffer.writef64(Scratch, offset, Math.quantize(value.x) + 0)
	buffer.writef64(Scratch, offset + F64_BYTES, Math.quantize(value.y) + 0)
	buffer.writef64(Scratch, offset + 2 * F64_BYTES, Math.quantize(value.z) + 0)

	return offset + 3 * F64_BYTES
end

--[[
    A ladder's id from its own box: the low 16 bits of the FNV-1a over its
    numbers at the 1/512 quantum, by their 8 bytes, with 0 skipped to 1
--]]

local function idOf(box: Box): number
	local length: number = put(box.center, 0)
	length = put(box.right, length)
	length = put(box.up, length)
	length = put(box.look, length)
	length = put(box.size, length)

	local id: number = Hash.range(Scratch, 0, length) % LADDER_IDS
	if id == 0 then
		id += 1
	end

	return id
end

--[[
    Registers a ladder, its CFrame turned into the step's numbers once, and
    gives back the closure that removes it. Its id comes from its own box,
    so two realms that register the same ladders in any order give each one
    the same id, and a ladder whose id another already holds is refused
--]]

function World.addLadder(world: World, cframe: CFrame, size: Vector3): () -> ()
	if not (size.X > 0 and size.Y > 0 and size.Z > 0) then
		error(`A ladder needs a size above 0 on every axis, and got {size}`)
	end

	local box: Box = Engine.box(cframe, size)
	local id: number = idOf(box)

	for _, other: Ladder in world.ladders do
		if other.id == id then
			local this: string = `The ladder at {box.center} sized {box.size}`
			local holder: string = `the ladder at {other.box.center} sized {other.box.size}`
			error(`{this} takes the id {id}, which {holder} already holds`)
		end
	end

	local ladder: Ladder = { id = id, box = box }
	table.insert(world.ladders, ladder)

	return function ()
		local index: number? = table.find(world.ladders, ladder)
		if index then
			table.remove(world.ladders, index)
		end
	end
end

--[[
    Hands the world the live players and NPCs this tick, each body's state
    where it stands now, so each step blocks against where the bodies before
    it already moved. A world's hull grid files the new list at its next test
--]]

function World.setBodies(world: World, bodies: { State })
	if type(bodies) ~= "table" then
		error(`A world's bodies must be a list of states, and got a {typeof(bodies)}`)
	end

	world.bodies = bodies
end

--[[
    Changes the world's gravity from an unwrapped tick on, so the ticks from
    it step under the new value and the ticks before it, a replay's among
    them, under the one before. A change on the latest change's tick
    replaces it, one before it changes nothing, and a gravity that is no
    finite number above 0 or a tick that is no whole number is refused
--]]

function World.setGravity(world: World, gravity: number, tick: number)
	if not Math.positive(gravity) then
		error(`World.setGravity takes a gravity that is a finite number above 0, and got {gravity}`)
	elseif type(tick) ~= "number" or tick % 1 ~= 0 then
		error(`World.setGravity takes a whole tick, and got {tick}`)
	end

	-- Whiteoak TODO: only the value before the latest change is kept, so two changes inside one replay window step
	-- its oldest replayed ticks under the middle one; a list of the changes still inside the window gives each its own
	local at: number? = world.gravityAt
	if at == nil or tick > at then
		world.gravityBefore = world.gravity
		world.gravityAt = tick
		world.gravity = gravity
	elseif tick == at then
		world.gravity = gravity
	end
end

--[[
    The gravity a simulation tick is under, the tick unwrapped with its
    fraction: the latest change's from its tick on, and the value before it
    for an earlier tick
--]]

function World.gravityFor(world: World, tick: number): number
	local changedAt: number? = world.gravityAt
	if changedAt ~= nil and tick < changedAt then
		return world.gravityBefore
	end

	return world.gravity
end

return World
