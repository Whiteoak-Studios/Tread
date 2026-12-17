--[[
    The step-in-parallel probe's query shapes: the parity spike's B4 shapes,
    each aimed into a slot's box, skimming a face or starting a hair off one,
    over slots read from their parts in plain numbers
--]]

--!strict
--!native
local ServerScriptService = game:GetService("ServerScriptService")

local Bits = require(ServerScriptService.Server.Parallel.Bits)
local Layout = require(script.Parent.Layout)

local RAY: number = Layout.RAY
local SPHERE: number = Layout.SPHERE
local AIMED: number = 16 -- Queries a slot gets in each kind aimed into its box
local GRAZING: number = 16 -- Queries skimming one of its faces
local NEAR: number = 24 -- Queries starting just off one of its faces
local AIM_SPREAD: number = 1.2 -- How far past the box's faces an aimed target may sit, as a share of the box
local AIM_BACK: number = 20 -- Studs an aimed query starts from its target
local AIM_REACH: number = 40
local GRAZE_GAPS: { number } = { 0, 0.001, 0.01, 0.1 } -- Studs above the face a grazing query skims
local GRAZE_SLOPES: { number } = { 0, 0.0001, 0.001, 0.01 } -- How steeply it closes on the face
local GRAZE_MARGIN: number = 4 -- Studs past the box a grazing query starts and ends
local NEAR_GAPS: { number } = { 0.0005, 0.002, 0.005, 0.01, 0.02, 0.05 } -- Studs off the face a near query starts
local NEAR_SPREAD: number = 0.9 -- How far across the face it may start, as a share of the face
local NEAR_TILT: number = 0.2 -- How far its direction may lean from straight into the face
local NEAR_REACH: number = 1
local MIN_LENGTH: number = 0.001 -- Below this a random direction is replaced by a fixed one
local AXES: number = 3
local SIDES: number = 2 -- A face is on the positive or the negative side of its axis
local HALF: number = 0.5
local ZERO: { number } = { 0, 0, 0 } -- Never written: every helper returns a new table

type Draw = Bits.Draw

-- A slot in plain numbers, read from its part
export type Slot = {
	center: { number },
	axes: { { number } }, -- Its X, Y and Z axes in world space
	half: { number }, -- Half its size along each axis
	reach: number, -- Half its diagonal
}

local Shapes = {
	QUERIES_PER_SLOT = AIMED + GRAZING + NEAR, -- Each kind's queries for one slot
	NEAR_SPREAD = NEAR_SPREAD,
	AXES = AXES,
	SIDES = SIDES,
	HALF = HALF,
	ZERO = ZERO,
}

-- The point a distance along a direction from a base, as a new table
local function along(base: { number }, direction: { number }, distance: number): { number }
	return {
		base[1] + direction[1] * distance,
		base[2] + direction[2] * distance,
		base[3] + direction[3] * distance,
	}
end

Shapes.along = along

-- A value scaled to length 1, or the fixed downward direction when it is too short to point anywhere
local function unit(value: { number }): { number }
	local length: number = math.sqrt(value[1] * value[1] + value[2] * value[2] + value[3] * value[3])
	if length < MIN_LENGTH then
		return { 0, -1, 0 }
	end

	return { value[1] / length, value[2] / length, value[3] / length }
end

-- A part's box in plain numbers: its center, its rotation's three columns and half its size
local function slotOf(part: BasePart): Slot
	local cframe: CFrame = part.CFrame
	local size: Vector3 = part.Size
	local half: { number } = { size.X * HALF, size.Y * HALF, size.Z * HALF }

	return {
		center = { cframe.Position.X, cframe.Position.Y, cframe.Position.Z },
		axes = {
			{ cframe.XVector.X, cframe.XVector.Y, cframe.XVector.Z },
			{ cframe.YVector.X, cframe.YVector.Y, cframe.YVector.Z },
			{ cframe.ZVector.X, cframe.ZVector.Y, cframe.ZVector.Z },
		},
		half = half,
		reach = math.sqrt(half[1] * half[1] + half[2] * half[2] + half[3] * half[3]),
	}
end

-- Each part's slot, in the list's order
function Shapes.slotsOf(parts: { BasePart }): { Slot }
	local slots: { Slot } = {}
	for _, part: BasePart in parts do
		table.insert(slots, slotOf(part))
	end

	return slots
end

-- How far an axis-aligned box of that half size reaches along a direction from its center
local function boxSupport(normal: { number }, half: { number }): number
	return math.abs(normal[1]) * half[1] + math.abs(normal[2]) * half[2] + math.abs(normal[3]) * half[3]
end

Shapes.boxSupport = boxSupport

-- How far a kind's cast shape reaches along a face's normal from its center
local function support(kind: number, normal: { number }, radius: number, hull: { number }): number
	if kind == RAY then
		return 0
	end

	if kind == SPHERE then
		return radius
	end

	return boxSupport(normal, hull)
end

--[[
    One query's start, direction and sphere radius: aimed into the box,
    skimming a face at a small height and slope, or starting a hair off a
    face and closing on it, each shape lifted clear by its own extent
--]]

function Shapes.shape(
	draw: Draw,
	slot: Slot,
	kind: number,
	query: number,
	radii: { number },
	hull: { number }
): ({ number }, { number }, number)
	local radius: number = radii[query % #radii + 1]

	if query <= AIMED then
		local x: number = Bits.uniform(draw, -1, 1) * slot.half[1] * AIM_SPREAD
		local y: number = Bits.uniform(draw, -1, 1) * slot.half[2] * AIM_SPREAD
		local z: number = Bits.uniform(draw, -1, 1) * slot.half[3] * AIM_SPREAD
		local target: { number } = along(along(along(slot.center, slot.axes[1], x), slot.axes[2], y), slot.axes[3], z)
		local dx: number = Bits.uniform(draw, -1, 1)
		local dy: number = Bits.uniform(draw, -1, 1)
		local dz: number = Bits.uniform(draw, -1, 1)
		local direction: { number } = unit({ dx, dy, dz })

		return along(target, direction, -AIM_BACK), along(ZERO, direction, AIM_REACH), radius
	end

	local axis: number = Bits.nextWord(draw) % AXES + 1
	local sign: number = Bits.nextWord(draw) % SIDES == 0 and 1 or -1
	local normal: { number } = along(ZERO, slot.axes[axis], sign)
	local across: number = axis % AXES + 1
	local other: number = across % AXES + 1
	local lift: number = slot.half[axis] + support(kind, normal, radius, hull)

	if query <= AIMED + GRAZING then
		local index: number = query - AIMED - 1
		local gap: number = GRAZE_GAPS[index % #GRAZE_GAPS + 1]
		local slope: number = GRAZE_SLOPES[(index // #GRAZE_GAPS) % #GRAZE_SLOPES + 1]
		local a: number = Bits.uniform(draw, -1, 1)
		local b: number = Bits.uniform(draw, -1, 1)
		local tangent: { number } = unit(along(along(ZERO, slot.axes[across], a), slot.axes[other], b))
		local run: number = slot.reach + GRAZE_MARGIN
		local start: { number } = along(along(slot.center, normal, lift + gap), tangent, -run)
		local direction: { number } = along(ZERO, unit(along(tangent, normal, -slope)), run + run)

		return start, direction, radius
	end

	local index: number = query - AIMED - GRAZING - 1
	local gap: number = NEAR_GAPS[index % #NEAR_GAPS + 1]
	local a: number = Bits.uniform(draw, -1, 1) * slot.half[across] * NEAR_SPREAD
	local b: number = Bits.uniform(draw, -1, 1) * slot.half[other] * NEAR_SPREAD
	local leanA: number = Bits.uniform(draw, -NEAR_TILT, NEAR_TILT)
	local leanB: number = Bits.uniform(draw, -NEAR_TILT, NEAR_TILT)
	local start: { number } =
		along(along(along(slot.center, normal, lift + gap), slot.axes[across], a), slot.axes[other], b)
	local closing: { number } = along(along(along(ZERO, normal, -1), slot.axes[across], leanA), slot.axes[other], leanB)

	return start, along(ZERO, unit(closing), NEAR_REACH), radius
end

return Shapes
