--[[
    A game's heightfield receives the complete directed segments, including
    the moving torso ray and the sides widened over the look-ahead. A miss
    passes the same segment on, even for lying bodies and sleepers
--]]

--!strict
local Environment = require("../../Environment")

local HARNESS: string = "tests/Fixtures/AntiEsp/Harness.luau"
local TOLERANCE: number = 0.00001 -- Studs lost subtracting the origin and adding it back
local TORSO: number = 4 -- The example's lead point
local PLAYER_RAYS: number = 6
local LYING_RAYS: number = 3
local HALF_LENGTH: number = 2.5 -- Studs along the lying box from its center to its head and feet
local LIFT: number = 1 -- Studs from the root to the lying box's center
local STEP: number = 1 / 20 -- Seconds between fresh pairs on the schedule's clock

type Ray = { origin: vector, finish: vector }
type Side = { slot: number, viewer: any, feet: vector, drift: vector, reach: number, right: number }

-- The example's eye heights after they settle, in studs on the eye grid
local EYES: { [string]: number } = { Stand = 4.15625, Crouch = 2.5, Downed = 0.96875 }

-- Right is +Z when looking along +X and -Z in reverse. Only the torso moves both ends
local function playerRays(eye: vector, viewer: Side, target: Side, points: { any }): { Ray }
	local expected: { Ray } = {}
	for index: number, point: any in points do
		local side: number = point.side
		if side ~= 0 then
			side += math.sign(side) * target.reach
		end

		local origin: vector = eye
		local finish: vector = target.feet + vector.create(0, point.up, viewer.right * side)
		if index == TORSO then
			origin += viewer.drift
			finish += target.drift
		end

		expected[index] = { origin = origin, finish = finish }
	end

	return expected
end

-- One directed pair's rays in order, checked independently of the casts that made them
local function compare(rays: { Ray }, expected: { Ray }, count: number): string?
	if #rays ~= count or #expected ~= count then
		return `{#rays} segments for {#expected} targets, expected {count} each`
	end

	for index: number, ray: Ray in rays do
		local wanted: Ray = expected[index]
		if not (vector.magnitude(ray.origin - wanted.origin) <= TOLERANCE) then
			return `ray {index} started at {ray.origin}, expected {wanted.origin}`
		elseif not (vector.magnitude(ray.finish - wanted.finish) <= TOLERANCE) then
			return `ray {index} ended at {ray.finish}, expected {wanted.finish}`
		end
	end

	return nil
end

return function (): (boolean, string | nil)
	local Harness: any = Environment.load(HARNESS)
	local AntiEsp: any = Harness.AntiEsp
	local clock: any = Harness.clock()
	local terrain: { Ray } = {}
	local stop: boolean = false
	local tick: number = 0

	local harness: any = Harness.new(function (_: any, server: any)
		server.antiEsp.terrainBlocked = function (origin: any, direction: any): boolean
			assert(typeof(origin) == "Vector3" and typeof(direction) == "Vector3", "A ray must carry two Vector3s")
			local from: vector = vector.create(origin.X, origin.Y, origin.Z)
			local move: vector = vector.create(direction.X, direction.Y, direction.Z)
			table.insert(terrain, { origin = from, finish = from + move })

			return stop
		end
	end, clock.read)
	harness.wall = Harness.solid

	local left: vector = vector.create(-10, 2, 3)
	local right: vector = vector.create(10, 5, 3)
	local a: number, first: any = harness:player("A", left)
	local b: number, second: any = harness:player("B", right)

	-- In the harness's 0.2 s round trip, A moves 1 stud along Z and B moves 2 along a 3:4 diagonal
	harness.states[a].velocity = vector.create(0, 0, 5)
	harness.states[b].velocity = vector.create(6, 0, 8)
	local players: { Side } = {
		{ slot = a, viewer = first, feet = left, drift = vector.create(0, 0, 1), reach = 1, right = 1 },
		{ slot = b, viewer = second, feet = right, drift = vector.create(1.2, 0, 1.6), reach = 2, right = -1 },
	}

	-- Facing zero, so both lie head toward -Z, whichever side the viewer stands on
	local feet: vector = vector.create(0, 3, -8)
	local lying: { number } = { harness:body("Sleeper", feet), harness:body("Body", feet) }

	local function check(viewer: any, slot: number, expected: { Ray }, count: number): string?
		for _, hit: boolean in { true, false } do
			stop = hit
			table.clear(terrain)
			AntiEsp.isHidden(viewer, slot)
			harness.world.clock = tick
			harness:slice(tick * STEP, nil, tick)
			tick += 1

			local verdict: string = AntiEsp.reason(viewer.key, slot)
			AntiEsp.leave(viewer.key)
			local problem: string? = compare(terrain, expected, count)
			if problem then
				return `terrain hit {hit}, {problem}`
			elseif verdict ~= "Hidden" then
				return `terrain hit {hit}, verdict {verdict} despite the solid native wall`
			elseif #harness.rays ~= (hit and 0 or count) then
				return `terrain hit {hit}, {#harness.rays} native casts`
			end

			for index: number, ray: any in harness.rays do
				if ray.origin ~= terrain[index].origin or ray.to ~= terrain[index].finish then
					return `native ray {index} received a different segment`
				end
			end
		end

		return nil
	end

	for index: number, side: Side in players do
		local target: Side = players[#players + 1 - index]
		for posture: string, height: number in EYES do
			harness.states[side.slot].posture = posture
			harness.states[side.slot].eyeHeight = height
			harness.states[target.slot].posture = posture
			local eye: vector = side.feet + vector.create(0, height, 0)
			local points: { any } = harness.server.antiEsp.aim[posture]
			local expected: { Ray } = playerRays(eye, side, target, points)
			local problem: string? = check(side.viewer, target.slot, expected, PLAYER_RAYS)
			if problem then
				return false, `{posture} from {side.feet}, {problem}`
			end

			local prone: { Ray } = {}
			for _, z: number in { -HALF_LENGTH, 0, HALF_LENGTH } do
				table.insert(prone, { origin = eye, finish = feet + vector.create(0, LIFT, z) })
			end

			for _, slot: number in lying do
				problem = check(side.viewer, slot, prone, LYING_RAYS)
				if problem then
					return false, `{posture} from {side.feet} to lying slot {slot}, {problem}`
				end
			end
		end
	end

	return true, nil
end
