--[[
    The grid of hull positions on X and Z the hull tests read in place of
    every body: each body filed by its place in the world's list in the
    bucket its cell wraps to, and the places a test's cells hold
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Constants)
local State = require(script.Parent.Parent.State)

local SLOTS: number = Constants.SLOTS -- The most bodies a grid files, one a slot
local ACROSS: number = 64 -- Buckets along each axis the cells tile, a power of 2 so a cell's wrap is exact anywhere
local U16_BYTES: number = 2

type Grid = State.Grid
type State = State.State
type World = State.World

local Grid = {}

--[[
    A grid whose cells are size studs on a side, with every body of a list
    filed in it by its place in the list
--]]

function Grid.new(size: number, bodies: { State }): Grid
	local grid: Grid = {
		size = size,
		bodies = bodies,
		count = 0,
		places = {},
		heads = buffer.create(ACROSS * ACROSS * U16_BYTES),
		following = buffer.create((SLOTS + 1) * U16_BYTES),
		preceding = buffer.create((SLOTS + 1) * U16_BYTES),
		buckets = buffer.create((SLOTS + 1) * U16_BYTES),
		found = table.create(SLOTS, 0),
	}

	Grid.refile(grid, bodies)

	return grid
end

-- The bucket a body's cell is filed in, its column and row each wrapped across the buckets
local function bucketOf(grid: Grid, state: State): number
	local at: vector = state.position
	local x: number, z: number = at.x, at.z

	-- A value less itself is 0 only when the value is finite
	if not (x - x == 0 and z - z == 0) then
		error(`The hull grid files a body only at a finite position, and got {at}`)
	end

	local size: number = grid.size

	return (math.floor(x / size) % ACROSS) * ACROSS + math.floor(z / size) % ACROSS
end

-- Files a place at the head of a bucket's list
local function file(grid: Grid, place: number, bucket: number)
	local heads: buffer = grid.heads
	local preceding: buffer = grid.preceding
	local first: number = buffer.readu16(heads, bucket * U16_BYTES)

	buffer.writeu16(grid.following, place * U16_BYTES, first)
	buffer.writeu16(preceding, place * U16_BYTES, 0)
	if first ~= 0 then
		buffer.writeu16(preceding, first * U16_BYTES, place)
	end

	buffer.writeu16(heads, bucket * U16_BYTES, place)
	buffer.writeu16(grid.buckets, place * U16_BYTES, bucket)
end

--[[
    Moves a filed place to the bucket its body's position lies in now, when
    that is another
--]]

local function move(grid: Grid, place: number, state: State)
	local bucket: number = bucketOf(grid, state)
	local filed: number = buffer.readu16(grid.buckets, place * U16_BYTES)
	if bucket == filed then
		return
	end

	local following: buffer = grid.following
	local preceding: buffer = grid.preceding
	local before: number = buffer.readu16(preceding, place * U16_BYTES)
	local after: number = buffer.readu16(following, place * U16_BYTES)

	if before == 0 then
		buffer.writeu16(grid.heads, filed * U16_BYTES, after)
	else
		buffer.writeu16(following, before * U16_BYTES, after)
	end

	if after ~= 0 then
		buffer.writeu16(preceding, after * U16_BYTES, before)
	end

	file(grid, place, bucket)
end
Grid.move = move

--[[
    Files every body of a list afresh, each by its place in it
--]]

function Grid.refile(grid: Grid, bodies: { State })
	local count: number = #bodies
	if not (count <= SLOTS) then
		error(`The hull grid files at most {SLOTS} bodies, and the world's list holds {count}`)
	end

	local places: { [State]: number } = grid.places
	buffer.fill(grid.heads, 0, 0)
	table.clear(places)

	for place: number = 1, count do
		local state: State = bodies[place]
		places[state] = place
		file(grid, place, bucketOf(grid, state))
	end

	grid.bodies = bodies
	grid.count = count
end

--[[
    Files every body of a list again where its position lies now, or files
    the list afresh when it isn't the one the grid filed last
--]]

function Grid.refresh(grid: Grid, bodies: { State })
	if grid.bodies ~= bodies then
		Grid.refile(grid, bodies)

		return
	end

	for place: number = 1, grid.count do
		move(grid, place, bodies[place])
	end
end

--[[
    The places of the bodies filed in the cells a box on X and Z touches,
    in the grid's found list, and how many. Nil and the list's length for a
    world with no grid or a box over more cells than the list holds bodies,
    a NaN or endless bound among them, so the test walks the whole list
--]]

function Grid.gather(world: World, lowX: number, highX: number, lowZ: number, highZ: number): ({ number }?, number)
	local bodies: { State } = world.bodies
	local grid: Grid? = world.grid
	if not grid then
		return nil, #bodies
	end

	if grid.bodies ~= bodies then
		Grid.refile(grid, bodies)
	end

	local size: number = grid.size
	local firstColumn: number = math.floor(lowX / size)
	local firstRow: number = math.floor(lowZ / size)
	local columns: number = math.floor(highX / size) - firstColumn + 1
	local rows: number = math.floor(highZ / size) - firstRow + 1
	if not (columns * rows <= grid.count) then
		return nil, grid.count
	end

	-- Past a full wrap of the buckets every one is already visited, so none is visited twice
	columns = math.min(columns, ACROSS)
	rows = math.min(rows, ACROSS)

	local heads: buffer = grid.heads
	local following: buffer = grid.following
	local found: { number } = grid.found
	local count: number = 0

	for column: number = 0, columns - 1 do
		local start: number = ((firstColumn + column) % ACROSS) * ACROSS

		for row: number = 0, rows - 1 do
			local place: number = buffer.readu16(heads, (start + (firstRow + row) % ACROSS) * U16_BYTES)

			while place ~= 0 do
				count += 1
				found[count] = place
				place = buffer.readu16(following, place * U16_BYTES)
			end
		end
	end

	return found, count
end

return Grid
