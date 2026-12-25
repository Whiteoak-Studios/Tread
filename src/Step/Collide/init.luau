--[[
    Collide-and-slide for the box hull: the move a body makes through the
    world and the other live hulls, depenetration, and the clear test a
    stand-up or an overlap check reads
--]]

--!strict
--!native
local Bounds = require(script.Parent.Bounds)
local Constants = require(script.Parent.Parent.Constants)
local Hulls = require(script.Parent.Hulls)
local Math = require(script.Parent.Math)
local State = require(script.Parent.State)
local Sweep = require(script.Sweep)

local SKIN: number = Constants.SKIN
local DEPENETRATION_FIRST: number = Constants.DEPENETRATION_FIRST
local DEPENETRATION_STEPS: number = Constants.DEPENETRATION_STEPS

-- Depenetration's level offsets at each distance: the four axes, then the four diagonals
local LEVEL: { vector } = {
	vector.create(1, 0, 0),
	vector.create(-1, 0, 0),
	vector.create(0, 0, 1),
	vector.create(0, 0, -1),
	vector.create(1, 0, 1),
	vector.create(1, 0, -1),
	vector.create(-1, 0, 1),
	vector.create(-1, 0, -1),
}

type Settings = State.Settings
type State = State.State
type World = State.World

local Collide = { support = Sweep.support }

--[[
    Moves a body by delta, the move its velocity makes this tick: on the
    ground its level part, with the step up and the snap, and in the air all
    of it, with the ground probe. Writes its position, its velocity less what
    pressed into surfaces, its ground and, on the ground, the height it last
    stood at, and gives back the body whose hull top it ends standing on
--]]

function Collide.move(state: State, delta: vector, world: World): State?
	-- A value less itself is 0 only when the value is finite
	if not (delta.x - delta.x == 0 and delta.y - delta.y == 0 and delta.z - delta.z == 0) then
		error(`A move must be finite on every axis, and got {delta}`)
	end

	local settings: Settings = world.settings
	local height: number = Hulls.height(state, settings)
	local width: number = settings.radius + settings.radius
	local size: vector = vector.create(width, height, width)
	local half: number = height / 2

	local standingOn: State? = Sweep.run(state, world, delta, size, half)

	-- A mantle's reach counts from here, which nothing else keeps once the body leaves the ground
	if state.grounded then
		state.groundHeight = state.position.y
	end

	return standingOn
end

--[[
    Whether a box at center is clear of the world's geometry: overlapping no
    collision part, and not sunk below the rest height under it. Touching
    counts as clear
--]]

function Collide.clear(center: vector, size: vector, world: World): boolean
	if not (size.x > 0 and size.y > 0 and size.z > 0) then
		error(`A box needs a size above 0 on every axis, and got {size}`)
	end

	if world.collision.overlap(center, size) then
		return false
	end

	local rest: number? = world.collision.rest(center, size)
	if rest and rest > center.y - size.y / 2 then
		return false
	end

	return true
end

--[[
    Whether a body's hull is clear, of the world and of the other live hulls,
    with its feet at x, y, z rounded to the quantum, leaving it there. The
    rounded spot is tested, since the end-of-step rounding would otherwise
    carry a hull beside a face turned off the axes back into it
--]]

local function settles(state: State, world: World, size: vector, half: number, x: number, y: number, z: number): boolean
	local feet: vector = vector.create(Math.quantize(x), Math.quantize(y), Math.quantize(z))
	if not Bounds.inside(feet) then
		return false
	end

	state.position = feet

	return Collide.clear(vector.create(feet.x, feet.y + half, feet.z), size, world) and not Hulls.block(state, world)
end

--[[
    Finds a body inside geometry and moves it to the first clear spot on the
    quantum: up by how far it sank, then at each growing distance up, along
    the four axes and along the four diagonals. The rest height is checked
    every time, and the exact overlap query when exact is set. Gives back
    nil when the body is clear or was moved clear, and when no spot is
    clear, leaves it where it was and gives how far it sank, 0 when it sank
    none
--]]

function Collide.depenetrate(state: State, world: World, exact: boolean): number?
	local settings: Settings = world.settings
	local height: number = Hulls.height(state, settings)
	local width: number = settings.radius + settings.radius
	local size: vector = vector.create(width, height, width)
	local half: number = height / 2
	local feet: vector = state.position
	local center: vector = vector.create(feet.x, feet.y + half, feet.z)

	local depth: number = 0
	local rest: number? = world.collision.rest(center, size)
	if rest and rest > feet.y then
		depth = rest - feet.y
	end

	local inside: boolean = depth > 0
	if not inside and exact then
		inside = world.collision.overlap(center, size)
	end

	if not inside then
		inside = Hulls.block(state, world)
	end

	if not inside then
		return nil
	end

	if depth > 0 and settles(state, world, size, half, feet.x, feet.y + depth + SKIN, feet.z) then
		return nil
	end

	local reach: number = DEPENETRATION_FIRST * width
	for _ = 1, DEPENETRATION_STEPS do
		if settles(state, world, size, half, feet.x, feet.y + reach, feet.z) then
			return nil
		end

		for _, way: vector in LEVEL do
			if settles(state, world, size, half, feet.x + way.x * reach, feet.y, feet.z + way.z * reach) then
				return nil
			end
		end

		reach += reach -- Each distance twice the one before
	end

	state.position = feet

	return depth
end

return Collide
