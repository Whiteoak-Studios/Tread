--[[
    A second on each fixture route at both rates, counting repeated downward
    sweeps. Removing the floor breaks support on that very tick. A stale
    answer to the same sweep falsely keeps the body grounded
--]]

--!strict
local Environment = require("../../Environment")

local STEP: string = "src/Step/init.luau"
local SCENE: string = "tests/Fixtures/Step/Scene.luau"
local GEOMETRY: string = "tests/Fixtures/Step/Geometry.luau"
local CASTS: string = "tests/Fixtures/Step/Collision.luau"
local COURSE: string = "tests/Fixtures/Step/Course.luau"
local CLEARANCE: number = 10 / 512 -- The floor skin rounded to the position quantum
local SEPARATION: number = 3 -- Studs to the other body's feet
local RATES: { number } = { 20, 30 }

type Query = { center: vector, size: vector, direction: vector, hit: any }
type Route = {
	name: string,
	x: number,
	z: number,
	move: boolean,
	hull: boolean?,
	remove: boolean?,
	stale: boolean?,
	repeated: number, -- Downward sweeps matching the tick before on each tick after the first
}

local ROUTES: { Route } = {
	{ name = "idle", x = 0, z = -1, move = false, repeated = 1 },
	{ name = "walk", x = 0, z = -1, move = true, repeated = 0 },
	{ name = "step", x = 6, z = -8, move = true, repeated = 0 },
	{ name = "tall hull", x = 0, z = -1, move = true, hull = true, repeated = 1 },
	{ name = "high riser", x = 8.5, z = 6, move = true, repeated = 2 },
	{ name = "wall", x = 18.5, z = -22, move = true, repeated = 2 },
	{ name = "floor removed", x = 0, z = -1, move = false, remove = true, repeated = 1 },
	{ name = "stale floor", x = 0, z = -1, move = false, remove = true, stale = true, repeated = 1 },
}

local function match(list: { Query }, query: Query): Query?
	for _, prior: Query in list do
		if prior.center == query.center and prior.size == query.size and prior.direction == query.direction then
			return prior
		end
	end

	return nil
end

return function (): (boolean, string | nil)
	local Step: any = Environment.load(STEP)
	local Scene: any = Environment.load(SCENE)
	local Geometry: any = Environment.load(GEOMETRY)
	local Casts: any = Environment.load(CASTS)
	local Course: any = Environment.load(COURSE)
	local feet: number = Geometry.floor + CLEARANCE

	local function run(route: Route, hz: number): string?
		local state: any = Scene.state(vector.create(route.x, feet, route.z), true)
		local bodies: { any } = { state }
		if route.hull then
			table.insert(bodies, Scene.state(vector.create(route.x + SEPARATION, feet, route.z), true))
		end

		local surface: any = Casts(Geometry.parts)
		local queries: any = table.clone(surface)
		local current: { Query } = {}
		local previous: { Query } = {}
		local repeats: number = 0
		local duplicates: number = 0
		local removed: boolean = false
		local replaced: boolean = false

		queries.rest = function (center: vector, size: vector): number?
			return surface.rest(center, size)
		end
		queries.overlap = function (center: vector, size: vector): boolean
			return surface.overlap(center, size)
		end
		queries.sweep = function (center: vector, size: vector, direction: vector): any
			local hit: any = surface.sweep(center, size, direction)
			if direction.y >= 0 or direction.x ~= 0 or direction.z ~= 0 then
				return hit
			end

			-- The fixture reuses a hit table. Keep a copy before another cast rewrites it
			local query: Query = { center = center, size = size, direction = direction, hit = hit and table.clone(hit) }
			if match(current, query) then
				duplicates += 1
			end

			local prior: Query? = match(previous, query)
			if prior then
				repeats += 1
				if route.stale then
					if removed and hit == nil and prior.hit then
						replaced = true
					end

					query.hit = prior.hit
				end
			end

			table.insert(current, query)
			return query.hit
		end

		local world: any = Scene.world(queries, bodies)
		world.delta = 1 / hz
		local command: any = Course.command()
		command.right = route.move and 1 or 0

		for tick: number = 1, hz do
			if route.remove and tick == hz then
				if not state.grounded then
					return "The body lost support before the floor was removed"
				end

				surface = Casts({})
				removed = true
			end

			previous, current = current, {}
			world.clock, world.tick, command.number = tick, tick, tick
			local _, stuck: number? = Step.advance(state, command, world)
			if stuck then
				return `Stuck on tick {tick} at {state.position}`
			end
		end

		local expected: number = route.repeated * (hz - 1)
		if route.stale and not replaced then
			return "The stale control never replaced a fresh miss with an old hit"
		elseif state.grounded ~= (not route.remove or route.stale == true) then
			return `Grounded was {state.grounded} after tick {hz}`
		elseif duplicates ~= 0 or repeats ~= expected then
			return `{duplicates} duplicate downward sweeps and {repeats} repeats, expected 0 and {expected}`
		end

		return nil
	end

	for _, rate: number in RATES do
		for _, route: Route in ROUTES do
			local reason: string? = run(route, rate)
			if reason then
				return false, `{route.name} at {rate} Hz. {reason}`
			end
		end
	end

	return true, nil
end
