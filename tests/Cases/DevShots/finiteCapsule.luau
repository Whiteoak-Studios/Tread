--[[
    A segment's first contact with a capsule through an end or its side,
    near-tangent long shots and the near end of a tilted chest among them.
    A hit on the body alone never awards the zone
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Mount = require("../../Fixtures/DevShots/Mount")

local Vector3: any = roblox.Vector3
local RIGHT: any = Vector3.new(1, 0, 0)
local UP: any = Vector3.new(0, 1, 0)
local RANGE: number = 768 -- Studs from a start to the capsule's axis
local RADIUS: number = 0.5
local HALF: number = 2 -- Studs from the standing capsule's middle to either end point
local UNDER: number = 1.5 -- Studs from a start below the standing capsule up to its lower end
local MARGIN: number = 1 / 256 -- Studs either side of tangency, which a Vector3 holds exactly
local WIDER: number = 1 -- Studs the body's radius is past its zone's
local EPSILON: number = 1e-8 -- Studs

-- The exact stored coordinates of a standing chest, leaned and tilted
local CHEST: any = {
	from = Vector3.new(-80.25, 7.9817070960998535, 119.72166442871094),
	to = Vector3.new(-80.75, 8.645120620727539, 119.16499328613281),
	radius = 0.9,
}

local ORIGIN: any = Vector3.new(-880.25, 7.405125617980957, 119.0345230102539)
local ENTRY: number = 799.9152221982 -- Studs to its side, close by the first end, from the stored coordinates
local PAST: number = 806 -- Studs, beyond the whole chest

return function (): (boolean, string | nil)
	local shots: any = Mount.new().Ballistics

	-- Swapping the end points cannot change a capsule. Each is met directly, then through a body wider than it
	local function check(shape: any, start: any, unit: any, length: number, expected: number?)
		local reverse: any = { from = shape.to, to = shape.from, radius = shape.radius }
		local body: any = { from = shape.from, to = shape.to, radius = shape.radius + WIDER }

		for _, capsule: any in { shape, reverse } do
			local at: number? = shots.enter(start, unit, length, capsule)
			local name: string?, distance: number = shots.zone(start, unit, length, body, { test = capsule })

			if expected == nil then
				assert(at == nil and name == nil and distance == 0, `Unexpected hit at {at} from {start}`)
			else
				assert(at and math.abs(at - expected) <= EPSILON, `Entry {at}, expected {expected} from {start}`)
				assert(name == "test" and distance == at, `Struck {name} at {distance}, entry {at} from {start}`)
			end
		end
	end

	local side: any = { from = Vector3.new(0, -HALF, 0), to = Vector3.new(0, HALF, 0), radius = RADIUS }
	local point: any = { from = Vector3.zero, to = Vector3.zero, radius = RADIUS }
	local inner: number = RADIUS - MARGIN
	local outer: number = RADIUS + MARGIN
	local hit: number = RANGE - math.sqrt(RADIUS * RADIUS - inner * inner)

	for _, shape: any in { side, point } do
		-- Just inside the edge, just outside it, and tangent where the segment ends
		check(shape, Vector3.new(-RANGE, 0, inner), RIGHT, RANGE, hit)
		check(shape, Vector3.new(-RANGE, 0, outer), RIGHT, RANGE + RADIUS, nil)
		check(shape, Vector3.new(-RANGE, 0, RADIUS), RIGHT, RANGE, RANGE)

		-- Straight on, ending at the capsule and just short of it, then a start inside with no length
		check(shape, Vector3.new(-RANGE, 0, 0), RIGHT, RANGE - RADIUS, RANGE - RADIUS)
		check(shape, Vector3.new(-RANGE, 0, 0), RIGHT, RANGE - RADIUS - EPSILON, nil)
		check(shape, Vector3.zero, RIGHT, 0, 0)
	end

	-- Along the axis, toward the capsule and away from it
	local under: any = Vector3.new(0, -HALF - RADIUS - UNDER, 0)
	check(side, under, UP, UNDER + RADIUS, UNDER)
	check(side, under, -UP, RANGE, nil)

	check(CHEST, ORIGIN, RIGHT, PAST, ENTRY)
	check(CHEST, ORIGIN, RIGHT, ENTRY - EPSILON, nil)

	return true, nil
end
