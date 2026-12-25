--[[
    The Occlusion scenario's box check: seeded segments Boxes.crosses
    accepts against Block parts of mixed sizes and turns, each cast on the
    engine to show it meets its part
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Boxes = require(Packages.Tread.Server.Boxes)
local Constants = require(Packages.Tread.Constants)
local Engine = require(Packages.Tread.Step.Engine)

local Anchored = require(ServerScriptService.Server.Functions.Anchored)

local ORIGIN: Vector3 = require(ServerScriptService.Server.Config.Occlusion).origin
local PLAY_BOUND: number = Constants.PLAY_BOUND
local HEIGHT_MIN: number = Constants.HEIGHT_MIN
local HEIGHT_MAX: number = Constants.HEIGHT_MAX
local INSET: number = Boxes.INSET -- How far crosses shrinks a kept box and grows its skin
local BOX_PARTS: number = require(ServerScriptService.Server.Config.Occlusion).box.parts
local BOX_SEGMENTS: number = require(ServerScriptService.Server.Config.Occlusion).box.segments
local BOX_TRIES: number = require(ServerScriptService.Server.Config.Occlusion).box.tries
local BOX_SPACING: number = require(ServerScriptService.Server.Config.Occlusion).box.spacing
local BOX_MARGIN: number = require(ServerScriptService.Server.Config.Occlusion).box.margin
local BOX_REACH: number = require(ServerScriptService.Server.Config.Occlusion).box.reach
local BOX_AHEAD: Vector3 = require(ServerScriptService.Server.Config.Occlusion).box.ahead
local BOX_SIZES: { number } = require(ServerScriptService.Server.Config.Occlusion).box.sizes
local GRAZES: { number } = require(ServerScriptService.Server.Config.Occlusion).box.grazes
local SKINS: { number } = require(ServerScriptService.Server.Config.Occlusion).box.skins
local LONG_BACK: number = require(ServerScriptService.Server.Config.Occlusion).box.long.back
local LONG_REACH: number = require(ServerScriptService.Server.Config.Occlusion).box.long.reach

-- A box check segment's kind, picked at random for each candidate
local THROUGH: number = 1 -- From outside the grown box, through a point anywhere in the shrunk one
local EDGE: number = 2 -- Through a point at the shrunk box's edge or corner, less a graze
local FACE: number = 3 -- Ending at a point just inside one of the shrunk box's faces, come in through it
local SKIN: number = 4 -- Starting just outside the grown skin
local LONG: number = 5 -- Through, from LONG_BACK to LONG_REACH studs back, toward the play bound on every world axis
local KINDS: number = 5

-- Where the box check's parts stand, one row at each along a direction: past the scenario's lanes, and at two
-- opposite corners of the play bound under the top of the height window, where positions round coarsest
local BOX_PLACES: { Place } = {
	{ at = ORIGIN + BOX_AHEAD, along = Vector3.new(1, 0, 0) },
	{
		at = Vector3.new(PLAY_BOUND - BOX_MARGIN, HEIGHT_MAX - BOX_MARGIN, BOX_MARGIN - PLAY_BOUND),
		along = Vector3.new(-1, 0, 0),
	},
	{
		at = Vector3.new(BOX_MARGIN - PLAY_BOUND, HEIGHT_MAX - BOX_MARGIN, PLAY_BOUND - BOX_MARGIN),
		along = Vector3.new(1, 0, 0),
	},
}

-- Where one row of parts starts, and the direction it runs in
type Place = {
	at: Vector3,
	along: Vector3,
}

local BoxCheck = {}

--[[
    The box check's Block parts, BOX_PARTS along each of its places,
    anchored and queryable, colliding with nothing, each turned at random
    and sized from BOX_SIZES, the first axis cycling through them all
--]]

function BoxCheck.parts(random: Random, parent: Instance): { Part }
	local parts: { Part } = {}
	local canCollide: boolean = false -- No body stands on or bumps into a box check part
	local canQuery: boolean = true -- The box check's casts meet it

	for _, place: Place in BOX_PLACES do
		for index: number = 1, BOX_PARTS do
			local size: Vector3 = Vector3.new(
				BOX_SIZES[#parts % #BOX_SIZES + 1],
				BOX_SIZES[random:NextInteger(1, #BOX_SIZES)],
				BOX_SIZES[random:NextInteger(1, #BOX_SIZES)]
			)
			local turn: CFrame = CFrame.Angles(
				random:NextNumber(-math.pi, math.pi),
				random:NextNumber(-math.pi, math.pi),
				random:NextNumber(-math.pi, math.pi)
			)

			local name: string = `BoxCheck{#parts + 1}`
			local cframe: CFrame = CFrame.new(place.at + place.along * ((index - 1) * BOX_SPACING)) * turn
			table.insert(parts, Anchored(name, size, cframe, canCollide, canQuery, parent))
		end
	end

	return parts
end

--[[
    The share of a move along one axis, from a coordinate inside a slab of a
    half-width, at which it leaves the slab
--]]

local function exit(at: number, move: number, half: number): number
	if move > 0 then
		return (half - at) / move
	elseif move < 0 then
		return (-half - at) / move
	end

	return math.huge
end

--[[
    How far along a direction a point inside a box of half-size grown
    leaves it, in the direction's lengths
--]]

local function leaving(point: Vector3, along: Vector3, grown: Vector3): number
	return math.min(exit(point.X, along.X, grown.X), exit(point.Y, along.Y, grown.Y), exit(point.Z, along.Z, grown.Z))
end

--[[
    Which way along one world axis leads away from the middle of the wire
    bounds from a coordinate, 1 from the middle
--]]

local function outward(coordinate: number): number
	return coordinate < 0 and -1 or 1
end

--[[
    Whether a point is inside the wire bounds, so a segment between two
    such points lies inside them too
--]]

local function bounded(point: vector): boolean
	return math.abs(point.x) <= PLAY_BOUND
		and math.abs(point.z) <= PLAY_BOUND
		and point.y >= HEIGHT_MIN
		and point.y <= HEIGHT_MAX
end

--[[
    One candidate segment of a kind in a part's own space: a point inside
    its shrunk box, pushed to an edge, a corner or a face for those kinds, a
    direction at random, for a long one turned away from the middle of the
    wire bounds on every world axis so its far start lies nearer it, a start
    past the grown box behind the point, and an end past it ahead or, for a
    face, the point
--]]

local function candidate(random: Random, part: Part, kind: number): (Vector3, Vector3)
	local half: Vector3 = part.Size / 2
	local inners: { number } = { half.X - INSET, half.Y - INSET, half.Z - INSET }
	local grown: Vector3 = half + Vector3.one * INSET
	local point: { number } = {}
	for axis: number = 1, 3 do
		point[axis] = random:NextNumber(-1, 1) * math.max(inners[axis], 0)
	end

	local face: number = random:NextInteger(1, 3)
	local side: number = random:NextInteger(0, 1) * 2 - 1
	local graze: number = GRAZES[random:NextInteger(1, #GRAZES)]
	local unit: Vector3 = random:NextUnitVector()
	local direction: { number } = { unit.X, unit.Y, unit.Z }

	if kind == EDGE then
		-- The two axes off the face at a shrunk face each, along an edge, and at random the face's own, at a corner
		for axis: number = 1, 3 do
			if axis ~= face or random:NextInteger(0, 1) == 1 then
				point[axis] = (random:NextInteger(0, 1) * 2 - 1) * math.max(inners[axis] - graze, 0)
			end
		end
	elseif kind == FACE then
		point[face] = side * math.max(inners[face] - graze, 0)
		direction[face] = -side * math.abs(direction[face])
	elseif kind == LONG then
		local world: Vector3 = part.CFrame:VectorToWorldSpace(unit)
		local at: Vector3 = part.Position
		local away: Vector3 = Vector3.new(
			math.abs(world.X) * outward(at.X),
			math.abs(world.Y) * outward(at.Y),
			math.abs(world.Z) * outward(at.Z)
		)
		local turned: Vector3 = part.CFrame:VectorToObjectSpace(away)
		direction = { turned.X, turned.Y, turned.Z }
	end

	local inside: Vector3 = Vector3.new(point[1], point[2], point[3])
	local along: Vector3 = Vector3.new(direction[1], direction[2], direction[3])

	local beyond: number = random:NextNumber(0, BOX_REACH)
	if kind == SKIN then
		beyond = SKINS[random:NextInteger(1, #SKINS)]
	elseif kind == LONG then
		beyond = random:NextNumber(LONG_BACK, LONG_REACH)
	end

	local origin: Vector3 = inside - along * (leaving(inside, -along, grown) + beyond)
	local finish: Vector3 = inside
	if kind ~= FACE then
		finish = inside + along * (leaving(inside, along, grown) + random:NextNumber(0, BOX_REACH))
	end

	return origin, finish
end

--[[
    Casts BOX_SEGMENTS segments at each box check part through
    Engine.occluder, each one inside the wire bounds that Boxes.crosses
    accepts against the part's box, and prints how many were cast, how many
    of them long, how many missed the part and met another. A long one's
    include list is its part alone, since from far back it may meet a
    neighbor first, and every other's is the check's. Adds a problem for any
    miss or other hit, and for a part the seed gives too few segments in its
    tries
--]]

function BoxCheck.cast(random: Random, parts: { Part }, include: { Instance }, problems: { string })
	local occluder: (origin: vector, direction: vector) -> Instance? = Engine.occluder(include)
	local box: buffer = buffer.create(Boxes.BOX_BYTES)
	local cast: number = 0
	local long: number = 0
	local misses: number = 0
	local others: number = 0
	local first: string? = nil -- The first miss or other hit, for the report

	for _, part: Part in parts do
		Boxes.writeBox(box, 0, part)
		local alone: (origin: vector, direction: vector) -> Instance? = Engine.occluder({ part })
		local accepted: number = 0
		local tries: number = 0

		while accepted < BOX_SEGMENTS and tries < BOX_SEGMENTS * BOX_TRIES do
			tries += 1

			local kind: number = random:NextInteger(THROUGH, KINDS)
			local localOrigin: Vector3, localFinish: Vector3 = candidate(random, part, kind)
			local origin: vector = Engine.toVector(part.CFrame:PointToWorldSpace(localOrigin))
			local finish: vector = Engine.toVector(part.CFrame:PointToWorldSpace(localFinish))

			if bounded(origin) and bounded(finish) and Boxes.crosses(box, 0, origin, finish) then
				accepted += 1
				cast += 1

				local met: Instance? = nil
				if kind == LONG then
					long += 1
					met = alone(origin, finish - origin)
				else
					met = occluder(origin, finish - origin)
				end

				if met == nil then
					misses += 1
				elseif met ~= part then
					others += 1
				end

				if met ~= part and first == nil then
					first = `{part.Name} of size {part.Size} from {origin} to {finish}, which met {met}`
				end
			end
		end

		if accepted < BOX_SEGMENTS then
			local gave: string = `{accepted} of its {BOX_SEGMENTS} segments in {tries} tries`
			table.insert(problems, `the box check's seed gave {part.Name} of size {part.Size} {gave}`)
		end
	end

	local counts: string = `{cast} box segments cast, {long} of them long, {misses} missed their part`
	print(`Occlusion: {counts} and {others} met another instance`)

	if misses > 0 or others > 0 then
		table.insert(problems, `{misses} box segments missed their part and {others} met another, first {first}`)
	elseif long == 0 then
		table.insert(problems, "the box check cast no long segment, so none from across the relevancy distance ran")
	end
end

return BoxCheck
