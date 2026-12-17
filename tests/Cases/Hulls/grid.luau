--[[
    The hull grid gives exactly what a walk of every body gives, in seeded
    sweeps, stands and box tests over mixed hulls, cell edges and ties, and
    again once bodies moved outside a step are filed again
--]]

--!strict
local Environment = require("../../Environment")

local HULLS: string = "src/Step/Hulls.luau"
local WORLD: string = "src/Step/World.luau"
local SCENE: string = "tests/Fixtures/Step/Scene.luau"
local CASTS: string = "tests/Fixtures/Step/Collision.luau"
local REFERENCE: string = "tests/Fixtures/Hulls/Reference.luau"
local SCATTER: string = "tests/Fixtures/Hulls/Scatter.luau"
local CONSTANTS: string = "src/Constants.luau"
local SEED: number = 5113
local CASES: number = 4000
local MOST_BODIES: number = 30 -- Besides the moving body, which the list holds too, as a world's does
local ROOM: number = 300 -- Studs kept inside the wire bounds, past the farthest a body lies or moves from the start
local NEAR_ORIGIN: number = 50 -- Studs either way of the origin half the cases start within, where float32 is finest
local SMALLEST_RADIUS: number = 0.3 -- The world's hull radius, at least and at most
local LARGEST_RADIUS: number = 2.5
local SHORTEST: number = 1 -- A crouched hull's height at least, and a standing one's at most
local TALLEST: number = 6
local SMALLEST_BOX: number = 0.2 -- Studs on each axis a box that is no hull spans, at least
local LARGEST_BOX: number = 60 -- And at most for a box test, which then spans more cells than the list holds bodies
local HULL_BOX: number = 0.8 -- The share of sweeps that move the body's own hull, the rest a box of any size
local EVEN: number = 0.5 -- A coin flip's share

-- How the world hears of the moves: each moved body filed again, every body refreshed, or a new list from
-- World.setBodies, some bodies left out and new ones added
local BY_BODY: number = 1 / 3
local BY_REFRESH: number = 2 / 3
local LEFT_OUT: number = 0.15
local MOST_ADDED: number = 3 -- New bodies the new list adds, at most

-- What the set must cover to prove anything: sweeps that meet a hull, those whose nearest is a tie, sweeps over few
-- enough cells for the grid to visit them, hulls met on a cell line, stands that block, boxes that overlap, and
-- cases whose second round follows moves
local LEAST_HITS: number = 1400
local LEAST_TIES: number = 150
local LEAST_GRIDDED: number = 2500
local LEAST_EDGE_HITS: number = 350
local LEAST_BLOCKS: number = 40000
local LEAST_OVERLAPS: number = 5000
local LEAST_MOVED: number = 3500

local DIRECTIONS: { string } = { "level", "down", "up", "diagonal", "x", "z", "zero" }

return function (): (boolean, string | nil)
	local Hulls: any = Environment.load(HULLS)
	local World: any = Environment.load(WORLD)
	local Scene: any = Environment.load(SCENE)
	local Constants: any = Environment.load(CONSTANTS)
	local Reference: any = Environment.load(REFERENCE)
	local Scatter: any = Environment.load(SCATTER)
	local collision: any = Environment.load(CASTS)({})
	local between: (number, number) -> number = Scatter.between
	local pick: <T>(list: { T }) -> T = Scatter.pick
	local skin: number = Constants.SKIN
	local fastest: number = Constants.VELOCITY_LIMIT * Scene.world(collision).delta -- A tick's move at the most
	local bound: number = Constants.PLAY_BOUND - ROOM
	local lowest: number = Constants.HEIGHT_MIN + ROOM
	local highest: number = Constants.HEIGHT_MAX - ROOM
	local reaches: { number } = { 0.1, 1, 4, fastest }

	local hits: number = 0
	local ties: number = 0
	local gridded: number = 0
	local edgeHits: number = 0
	local blocked: number = 0
	local overlapping: number = 0
	local movedRounds: number = 0

	math.randomseed(SEED)

	for index: number = 1, CASES do
		local settings: any = table.clone(Scene.settings)
		settings.radius = between(SMALLEST_RADIUS, LARGEST_RADIUS)
		settings.standing = between(SHORTEST, TALLEST)
		settings.crouched = between(SHORTEST, settings.standing)
		local radius: number = settings.radius

		local start: vector
		if math.random() < EVEN then
			start = vector.create(
				between(-NEAR_ORIGIN, NEAR_ORIGIN),
				between(lowest, highest),
				between(-NEAR_ORIGIN, NEAR_ORIGIN)
			)
		else
			start = vector.create(between(-bound, bound), between(lowest, highest), between(-bound, bound))
		end

		local state: any = Scene.state(start, true)
		Scatter.restyle(state)

		local size: vector
		if math.random() < HULL_BOX then
			size = vector.create(2 * radius, Hulls.height(state, settings), 2 * radius)
		else
			size = vector.create(
				between(SMALLEST_BOX, TALLEST),
				between(SMALLEST_BOX, TALLEST),
				between(SMALLEST_BOX, TALLEST)
			)
		end

		local kind: string = pick(DIRECTIONS)
		local center: vector = start + vector.create(0, size.y / 2, 0)
		local direction: vector = Scatter.move(kind, pick(reaches))
		local endX: number = center.x + direction.x
		local endZ: number = center.z + direction.z
		local halfX: number = size.x / 2 + radius
		local halfZ: number = size.z / 2 + radius
		local lowX: number = math.min(center.x, endX) - halfX
		local highX: number = math.max(center.x, endX) + halfX
		local lowZ: number = math.min(center.z, endZ) - halfZ
		local highZ: number = math.max(center.z, endZ) + halfZ

		local world: any = Scene.world(collision, {})
		world.settings = settings
		Hulls.createGrid(world)

		-- The grid's cell, as Hulls.createGrid sizes it, the bodies on cell lines and the bodies besides the moving
		-- one, and what the scatter places them about
		local cell: number = world.grid.size
		local edged: { [any]: boolean } = {}
		local others: { any } = {}
		local layout: { [string]: any } = {
			settings = settings,
			start = start,
			center = center,
			size = size,
			kind = kind,
			direction = direction,
			halfX = halfX,
			halfZ = halfZ,
			lowX = lowX,
			highX = highX,
			lowZ = lowZ,
			highZ = highZ,
			cell = cell,
			edged = edged,
			others = others,
			onPath = {},
		}

		for _ = 1, math.random(MOST_BODIES) do
			local other: any = Scene.state(start, true)
			Scatter.restyle(other)
			Scatter.place(layout, other)
			table.insert(others, other)
		end

		local bodies: { any } = table.clone(others)
		table.insert(bodies, math.random(#bodies + 1), state)
		World.setBodies(world, bodies)

		-- Every test against its walk, the sweep's tied body included
		local function compare(round: string): (boolean, string | nil)
			local distance: number, normal: vector, body: any = Hulls.sweep(state, center, size, direction, world)
			local wantDistance: number, wantNormal: vector, wantBody: any, wantTies: number =
				Reference.sweep(Hulls, skin, state, center, size, direction, world)
			if distance ~= wantDistance or normal ~= wantNormal or body ~= wantBody then
				local found: string = `Hulls.sweep in case {index}, {round}, gave {distance} and {normal}`
				local wanted: string = `{wantDistance} and {wantNormal} from the walk`

				return false, `{found}, where {wanted} were expected, the same body {body == wantBody}`
			end

			if wantBody then
				hits += 1

				if wantTies > 1 then
					ties += 1
				end

				if edged[wantBody] then
					edgeHits += 1
				end
			end

			-- Whether the sweep's bounds span few enough cells for the grid to visit them
			local columns: number = math.floor((highX + skin) / cell) - math.floor((lowX - skin) / cell) + 1
			local rows: number = math.floor((highZ + skin) / cell) - math.floor((lowZ - skin) / cell) + 1
			if state.moveMode == "Walk" and direction ~= vector.zero and columns * rows <= #world.bodies then
				gridded += 1
			end

			for _, standing: any in world.bodies do
				local wanted: boolean = Reference.block(Hulls, standing, world)
				if Hulls.block(standing, world) ~= wanted then
					local found: string = `Hulls.block in case {index}, {round}, gave {not wanted}`

					return false, `{found}, where the walk gave {wanted}`
				end

				if wanted then
					blocked += 1
				end
			end

			-- Mostly small, and now and then wide enough to span more cells than the list holds bodies
			local boxSize: vector = vector.create(
				between(SMALLEST_BOX, LARGEST_BOX) ^ 2 / LARGEST_BOX + SMALLEST_BOX,
				between(SMALLEST_BOX, TALLEST),
				between(SMALLEST_BOX, LARGEST_BOX) ^ 2 / LARGEST_BOX + SMALLEST_BOX
			)
			local boxCenter: vector = pick(world.bodies).position
				+ vector.create(between(-cell, cell), between(-TALLEST, TALLEST), between(-cell, cell))
			local box: { [string]: vector } = Scatter.turned(boxCenter, boxSize)

			local wantOverlap: boolean = Reference.overlaps(Hulls, box, world)
			if Hulls.overlaps(box, world) ~= wantOverlap then
				local found: string = `Hulls.overlaps in case {index}, {round}, gave {not wantOverlap}`

				return false, `{found}, where the walk gave {wantOverlap}`
			end

			if wantOverlap then
				overlapping += 1
			end

			return true, nil
		end

		local passed: boolean, reason: string? = compare("as placed")
		if not passed then
			return false, reason
		end

		-- Bodies moved outside a step, as a teleport, a spawn's depenetration or a mode change moves them
		local moved: { any } = Scatter.displace(layout, bodies)

		local told: number = math.random()
		if told < BY_BODY then
			for _, other: any in moved do
				Hulls.moved(world, other)
			end
		elseif told < BY_REFRESH then
			Hulls.refresh(world)
		else
			local list: { any } = {}
			for _, other: any in bodies do
				if other == state or math.random() >= LEFT_OUT then
					table.insert(list, other)
				end
			end

			for _ = 1, math.random(0, MOST_ADDED) do
				local other: any = Scene.state(start, true)
				Scatter.restyle(other)
				Scatter.place(layout, other)
				table.insert(list, math.random(#list + 1), other)
			end

			World.setBodies(world, list)
		end

		if #moved > 0 then
			movedRounds += 1
		end

		passed, reason = compare("after the moves")
		if not passed then
			return false, reason
		end
	end

	if
		hits < LEAST_HITS
		or ties < LEAST_TIES
		or gridded < LEAST_GRIDDED
		or edgeHits < LEAST_EDGE_HITS
		or blocked < LEAST_BLOCKS
		or overlapping < LEAST_OVERLAPS
		or movedRounds < LEAST_MOVED
	then
		local sweeps: string =
			`{hits} hits, {ties} ties, {gridded} sweeps on the grid, {edgeHits} hulls met on a cell line`
		local rest: string =
			`{blocked} blocked stands, {overlapping} overlapping boxes and {movedRounds} rounds after moves`

		return false, `The random set covered only {sweeps}, {rest}, under the least each needs`
	end

	return true, nil
end
