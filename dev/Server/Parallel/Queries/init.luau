--[[
    The step-in-parallel probe's queries: slots picked from a part list, the
    parity spike's B4 shapes planned over them for the step's four casts and
    the overlap probe's boxes, each cast or answered into raw f64s
--]]

--!strict
--!native
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Merge = require(ReplicatedStorage.Packages.Tread.Functions.Merge)
local State = require(ReplicatedStorage.Packages.Tread.Step.State)

local Bits = require(ServerScriptService.Server.Parallel.Bits)
local Compare = require(script.Compare)
local Layout = require(script.Layout)
local Shapes = require(script.Shapes)
local Types = require(script.Parent.Config.Types.Queries)

local RAY: number = Layout.RAY
local SWEEP: number = Layout.SWEEP
local SPHERE: number = Layout.SPHERE
local REST: number = Layout.REST
local F64_BYTES: number = Layout.VALUE_BYTES
local PLAN_WIDTH: number = Layout.PLAN_WIDTH
local ORIGIN: number = Layout.ORIGIN
local DIRECTION: number = Layout.DIRECTION
local RADIUS: number = Layout.RADIUS
local RESULT_WIDTH: number = Layout.RESULT_WIDTH
local DISTANCE: number = Layout.DISTANCE
local BOX_WIDTH: number = Layout.BOX_WIDTH
local SIZE: number = Layout.SIZE
local OVERLAP_WIDTH: number = Layout.OVERLAP_WIDTH
local OUTSIDE: number = Layout.OUTSIDE
local FOUND: number = Layout.FOUND
local UNUSED: number = Layout.UNUSED
local QUERIES_PER_SLOT: number = Shapes.QUERIES_PER_SLOT
local NEAR_SPREAD: number = Shapes.NEAR_SPREAD
local AXES: number = Shapes.AXES
local SIDES: number = Shapes.SIDES
local HALF: number = Shapes.HALF
local ZERO: { number } = Shapes.ZERO
local WORD_BYTES: number = Bits.WORD_BYTES
-- Studs a box's nearest point sits off a slot's face, inside it, touching it or clear, at the near queries' gaps
local BOX_GAPS: { number } = { -0.05, -0.02, -0.01, -0.005, -0.002, -0.0005, 0, 0.0005, 0.002, 0.005, 0.01, 0.02, 0.05 }

export type Tally = Types.Tally
export type OverlapTally = Types.OverlapTally

type Collision = State.Collision
type Draw = Bits.Draw
type Hit = State.Hit
type Slot = Shapes.Slot

local Queries = {}

--[[
    Count of the parts with CanCollide and CanQuery on, in an order that
    depends only on the list's order and the seed, erroring with both
    numbers when fewer qualify
--]]

function Queries.slots(parts: { BasePart }, count: number, seed: number): { BasePart }
	local qualifying: { BasePart } = {}
	for _, part: BasePart in parts do
		if part.CanCollide and part.CanQuery then
			table.insert(qualifying, part)
		end
	end

	if #qualifying < count then
		error(`{count} slots were asked for, and {#qualifying} of {#parts} parts have CanCollide and CanQuery on`)
	end

	-- A Fisher-Yates shuffle's first picks, each from the parts not picked yet
	local draw: Draw = Bits.seeded(seed)
	local picked: { BasePart } = {}
	for index: number = 1, count do
		local pick: number = index + Bits.nextWord(draw) % (#qualifying - index + 1)
		qualifying[index], qualifying[pick] = qualifying[pick], qualifying[index]
		picked[index] = qualifying[index]
	end

	return picked
end

-- Each part's place in the list, from 1, which a result records its hit by
function Queries.indexOf(parts: { BasePart }): { [Instance]: number }
	local index: { [Instance]: number } = {}
	for place: number, part: BasePart in parts do
		index[part] = place
	end

	return index
end

-- Writes values as f64s from a byte offset, giving the offset after them
local function put(stream: buffer, at: number, values: { number }): number
	for index: number, value: number in values do
		buffer.writef64(stream, at + (index - 1) * F64_BYTES, value)
	end

	return at + #values * F64_BYTES
end

-- The vector of the three f64s from a byte offset
local function vectorAt(stream: buffer, at: number): vector
	return vector.create(
		buffer.readf64(stream, at),
		buffer.readf64(stream, at + F64_BYTES),
		buffer.readf64(stream, at + 2 * F64_BYTES)
	)
end

--[[
    Every query of every kind over the slots, kind by kind and slot by slot
    within a kind, one record each of PLAN_WIDTH f64s. A rest takes its
    start from the box's shape and has no direction, and only a sphere
    keeps its radius
--]]

function Queries.plan(slots: { BasePart }, hull: Vector3, radii: { number }, seed: number): buffer
	if #radii == 0 then
		error("radii must give at least one sphere radius")
	end

	local shapes: { Slot } = Shapes.slotsOf(slots)
	local half: { number } = { hull.X * HALF, hull.Y * HALF, hull.Z * HALF }
	local plan: buffer = buffer.create(#Layout.KINDS * #shapes * QUERIES_PER_SLOT * PLAN_WIDTH * F64_BYTES)
	local at: number = 0

	for kind: number = 1, #Layout.KINDS do
		-- Each kind starts its generator from the seed, so every kind casts the same shapes, lifted by its own extent
		local draw: Draw = Bits.seeded(seed)

		for _, slot: Slot in shapes do
			for query: number = 1, QUERIES_PER_SLOT do
				local origin: { number }, toward: { number }, radius: number =
					Shapes.shape(draw, slot, kind, query, radii, half)
				local direction: { number } = kind == REST and ZERO or toward
				local kept: number = kind == SPHERE and radius or UNUSED

				local values: { number } =
					{ kind, origin[1], origin[2], origin[3], direction[1], direction[2], direction[3], kept }
				at = put(plan, at, values)
			end
		end
	end

	return plan
end

--[[
    Each query of a plan through its cast, one record each of RESULT_WIDTH
    f64s, zeros for a miss. A rest records 1 and its height in the distance
    field when it finds one. The casts hand back one hit table they reuse,
    so each hit is read before the next cast
--]]

function Queries.cast(plan: buffer, hull: Vector3, collision: Collision, index: { [Instance]: number }): buffer
	if buffer.len(plan) % (PLAN_WIDTH * F64_BYTES) ~= 0 then
		error(`A plan of {buffer.len(plan)} B holds no whole number of {PLAN_WIDTH * F64_BYTES} B queries`)
	end

	local queries: number = Layout.held(plan, PLAN_WIDTH)
	local size: vector = vector.create(hull.X, hull.Y, hull.Z)
	local results: buffer = buffer.create(queries * RESULT_WIDTH * F64_BYTES)

	for query: number = 0, queries - 1 do
		local at: number = query * PLAN_WIDTH * F64_BYTES
		local out: number = query * RESULT_WIDTH * F64_BYTES
		local kind: number = buffer.readf64(plan, at)
		local origin: vector = vectorAt(plan, at + ORIGIN * F64_BYTES)
		local direction: vector = vectorAt(plan, at + DIRECTION * F64_BYTES)

		if kind == REST then
			local height: number? = collision.rest(origin, size)
			if height then
				put(results, out, { FOUND })
				put(results, out + DISTANCE * F64_BYTES, { height })
			end

			continue
		end

		local hit: Hit?
		if kind == RAY then
			hit = collision.ray(origin, direction)
		elseif kind == SWEEP then
			hit = collision.sweep(origin, size, direction)
		elseif kind == SPHERE then
			hit = collision.sphere(origin, buffer.readf64(plan, at + RADIUS * F64_BYTES), direction)
		else
			error(`Plan query {query + 1} holds kind {kind}, which no cast has`)
		end

		if hit then
			local place: number = OUTSIDE
			local instance: Instance? = hit.instance
			if instance then
				place = index[instance] or OUTSIDE
			end

			local values: { number } = {
				place,
				hit.position.x,
				hit.position.y,
				hit.position.z,
				hit.normal.x,
				hit.normal.y,
				hit.normal.z,
				hit.distance,
				hit.material.Value,
			}
			put(results, out, values)
		end
	end

	return results
end

--[[
    Count boxes at the hull's size, axis aligned, each near a face of the
    slots in turn, its nearest point off the face by BOX_GAPS in turn and
    its center spread across the face, so some overlap and some do not.
    One record each of BOX_WIDTH f64s
--]]

function Queries.boxes(slots: { BasePart }, hull: Vector3, count: number, seed: number): buffer
	if #slots == 0 then
		error("Boxes need at least one slot to sit beside")
	end

	local shapes: { Slot } = Shapes.slotsOf(slots)
	local half: { number } = { hull.X * HALF, hull.Y * HALF, hull.Z * HALF }
	local draw: Draw = Bits.seeded(seed)
	local boxes: buffer = buffer.create(count * BOX_WIDTH * F64_BYTES)
	local at: number = 0

	for box: number = 1, count do
		local slot: Slot = shapes[(box - 1) % #shapes + 1]
		local gap: number = BOX_GAPS[(box - 1) % #BOX_GAPS + 1]
		local axis: number = Bits.nextWord(draw) % AXES + 1
		local sign: number = Bits.nextWord(draw) % SIDES == 0 and 1 or -1
		local normal: { number } = Shapes.along(ZERO, slot.axes[axis], sign)
		local across: number = axis % AXES + 1
		local other: number = across % AXES + 1
		local a: number = Bits.uniform(draw, -1, 1) * slot.half[across] * NEAR_SPREAD
		local b: number = Bits.uniform(draw, -1, 1) * slot.half[other] * NEAR_SPREAD
		local lift: number = slot.half[axis] + Shapes.boxSupport(normal, half) + gap
		local center: { number } = Shapes.along(
			Shapes.along(Shapes.along(slot.center, normal, lift), slot.axes[across], a),
			slot.axes[other],
			b
		)

		at = put(boxes, at, { center[1], center[2], center[3], hull.X, hull.Y, hull.Z })
	end

	return boxes
end

-- Each box through the overlap query, one record each of OVERLAP_WIDTH f64s, 1 for an overlap and 0 for none
function Queries.overlaps(boxes: buffer, overlap: (center: vector, size: vector) -> boolean): buffer
	local count: number = Layout.held(boxes, BOX_WIDTH)
	local answers: buffer = buffer.create(count * OVERLAP_WIDTH * F64_BYTES)

	for box: number = 0, count - 1 do
		local at: number = box * BOX_WIDTH * F64_BYTES
		if overlap(vectorAt(boxes, at), vectorAt(boxes, at + SIZE * F64_BYTES)) then
			put(answers, box * OVERLAP_WIDTH * F64_BYTES, { FOUND })
		end
	end

	return answers
end

-- The FNV hash of a whole stream's 32-bit words, so a clone can show the main thread its plan matches
function Queries.hash(stream: buffer): number
	local size: number = buffer.len(stream)
	if size % WORD_BYTES ~= 0 then
		error(`A stream of {size} B holds no whole number of {WORD_BYTES} B words to hash`)
	end

	return Bits.fnv(stream, 0, size)
end

-- Every function a part lists is defined with its signature, and every function a file defines is listed
local _: Types.Own, _: Types.Compare = Queries, Compare
local _: typeof(Queries), _: typeof(Compare) = Queries :: Types.Own, Compare :: Types.Compare

-- Each sibling's functions join the module's table, and a name defined twice stops the load
Merge(Queries, { Compare }, "Queries")

return Queries :: Types.Queries
