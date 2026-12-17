--[[
    Every present body against a viewer the run could change: its relevancy
    and band by its kind, whether anti-ESP hides it, and the stretch that
    follows, each part timed into the turn's clocks
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Parent.Constants)
local Pending = require(script.Parent.Pending)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.Turn)
local Viewers = require(script.Parent.Viewers)

local SLOTS: number = Constants.SLOTS

-- What a viewer holds for a slot, a bit each but the last three, which count the band edges the slot is inside, from
-- the outermost in, so 0 is the farthest band; an NPC's one edge is npcs.near
local RELEVANT: number = 2 ^ 0 -- Inside its relevancy for the slot's kind
local PAST: number = 2 ^ 1 -- The pending reveal is of a player its last run held culled, so it carries its past
local CULLED: number = 2 ^ 2 -- Relevant and hidden by anti-ESP this run, so its steps may be heard
local SENT: number = 2 ^ 3 -- Currently sent: from the tick its reveal is first carried until its hide is
local REVEAL: number = 2 ^ 4 -- A reveal pending
local HIDE: number = 2 ^ 5 -- A hide pending
local VISIBILITY_CARRIED: number = 2 ^ 6 -- The pending reveal or hide has ridden a block since it last changed
local LOOK: number = 2 ^ 7 -- The look pending
local LOOK_CARRIED: number = 2 ^ 8
local HELD: number = 2 ^ 9 -- The held item pending
local HELD_CARRIED: number = 2 ^ 10
local OWN: number = 2 ^ 11 -- The viewer's own character, whose looks it is given and which it is never sent
local EDGES_AT: number = 13 -- The first of the edge count's bits
local EDGES_WIDTH: number = 3 -- Its bits, which count up to Constants.MAX_BANDS less 1 edges
local EDGES: number = (2 ^ EDGES_WIDTH - 1) * 2 ^ EDGES_AT -- All of them, cleared whenever relevancy is
local LOOKS: number = LOOK + LOOK_CARRIED + HELD + HELD_CARRIED
local STRETCH: number = SENT + REVEAL + HIDE + VISIBILITY_CARRIED + LOOKS + PAST -- All a stretch of being sent holds
local KEEP: number = RELEVANT + SENT + REVEAL + HIDE + LOOK + HELD + OWN -- Any of these keeps a slot tracked

type Cells = Types.Cells
type Clock = Types.Clock
type Grid = Types.Grid
type Past = Types.Past
type Ports = Types.Ports
type View = Types.View
type Viewer = Types.Viewer
type World = Types.World

local KIND_CODES: { [string]: number } = Store.KIND_CODES
local PLAYER: number = KIND_CODES.Player
local NPC: number = KIND_CODES.Npc
local SLEEPER: number = KIND_CODES.Sleeper

local LAP: { [string]: number } = Store.LAP
local World: World = Store.world
local Present: buffer = World.present
local Generations: buffer = World.generations
local Kinds: buffer = World.kinds
local LookVersions: buffer = World.lookVersions
local LookLives: buffer = World.lookLives
local HeldVersions: buffer = World.heldVersions
local Invisible: buffer = World.invisible
local Clock: Clock = Store.clock
local Past: Past = Store.past
local Ports: Ports = Store.ports

local settle: (view: View, slot: number, flags: number, wanted: boolean, generation: number) -> number = Pending.settle
local track: (view: View, slot: number) -> () = Pending.track
local trim: <T>(list: { T }, count: number) -> () = Viewers.trim

local Relevancy = {}

-- Adds the seconds since the part being timed began to that part of the run's turns, and begins the next part
local function lapped(part: number)
	local now: number = os.clock()
	local at: number = part * 8
	buffer.writef64(Clock.laps, at, buffer.readf64(Clock.laps, at) + now - Clock.from)
	Clock.from = now
end
Relevancy.lapped = lapped

--[[
    Every other present body against the viewer that the run could change:
    those in the cells its kind's reach spans, the lesser of the kind's
    radius and the viewer's distance, and each it holds anything for
    elsewhere. Any other holds nothing and is out of its kind's reach, where
    it can't be wanted, so it stays as it is. Each gets its relevancy and
    band by its kind, a player and a body entering each at the inner radius
    and leaving past the outer, and one holding nothing out of range is done;
    the rest, in the order the states were walked, get whether anti-ESP
    hides them, which leaves them culled, and the stretch that follows.
    Invisible bodies are wanted by no one and never culled
--]]

function Relevancy.consider(view: View, viewer: Viewer, own: number?)
	local clocked: boolean = Clock.on
	local origin: vector = viewer.position
	local distance: number = view.distance
	local grid: Grid = Store.radii.grid
	local bound: number = Constants.PLAY_BOUND
	local run: number = Store.run

	-- f32 rounding moves an offset by under a millionth of its length, so the cells reach that much past each kind's
	-- reach, and no body found inside it lies outside them
	local slack: number = 2 ^ -20
	local covered: boolean = true

	for _, cells: Cells in grid.cells do
		-- A kind with no body this run keeps the empty reach the run gave it
		if cells.eastmost < 0 then
			continue
		end

		local size: number = cells.size
		local last: number = cells.across - 1
		local reach: number = math.min(cells.radius, distance) * (1 + slack)
		local west: number = (origin.x - reach + bound) // size
		local east: number = (origin.x + reach + bound) // size
		local south: number = (origin.z - reach + bound) // size
		local north: number = (origin.z + reach + bound) // size

		-- Held to the grid's edges as each body was, a NaN to its first cell
		west = west >= 0 and math.min(west, last) or 0
		east = east >= 0 and math.min(east, last) or 0
		south = south >= 0 and math.min(south, last) or 0
		north = north >= 0 and math.min(north, last) or 0

		local westmost: number, eastmost: number = cells.westmost, cells.eastmost
		local southmost: number, northmost: number = cells.southmost, cells.northmost
		if west > westmost or east < eastmost or south > southmost or north < northmost then
			covered = false
		end

		-- And to the cells holding the kind's bodies, which every body of it lies in, so a kind with none gathers none
		cells.west = math.max(west, westmost)
		cells.east = math.min(east, eastmost)
		cells.south = math.max(south, southmost)
		cells.north = math.min(north, northmost)
	end

	-- Cells that span every cell holding a body of each kind hold every body, which then go in the walk's own order
	local walkOrder: buffer = grid.walk
	local visits: { number } = grid.visits
	local count: number = grid.count

	if not covered then
		-- The cells' bodies, each as its place in the walk of the states times SLOTS plus its slot, in the walk's
		-- order within each cell
		local following: buffer = grid.following
		local orders: buffer = grid.orders
		count = 0

		for _, cells: Cells in grid.cells do
			local heads: buffer = cells.heads
			local across: number = cells.across

			for row: number = cells.south, cells.north do
				for column: number = cells.west, cells.east do
					local entry: number = buffer.readu16(heads, (row * across + column) * 2)
					while entry ~= 0 do
						local slot: number = entry - 1
						count += 1
						visits[count] = buffer.readu16(orders, slot * 2) * SLOTS + slot
						entry = buffer.readu16(following, slot * 2)
					end
				end
			end
		end

		-- And each slot it holds anything for outside its kind's cells, which lies outside its kind's reach. Most are
		-- players, whose cells are read once
		local players: Cells = grid.cells[PLAYER + 1]
		local west: number, east: number, south: number, north: number =
			players.west, players.east, players.south, players.north

		for _, slot: number in view.tracked do
			if buffer.readu32(Present, slot * 4) == run then
				local column: number = buffer.readu16(grid.columns, slot * 2)
				local row: number = buffer.readu16(grid.rows, slot * 2)
				local kind: number = buffer.readu8(Kinds, slot)
				local inside: boolean

				if kind == PLAYER then
					inside = column >= west and column <= east and row >= south and row <= north
				else
					local cells: Cells = grid.cells[kind + 1]
					inside = column >= cells.west and column <= cells.east and row >= cells.south and row <= cells.north
				end

				if not inside then
					count += 1
					visits[count] = buffer.readu16(orders, slot * 2) * SLOTS + slot
				end
			end
		end
	end

	grid.visited += count

	if clocked then
		lapped(LAP.gather)
	end

	-- Out of range and holding nothing is all the rest would leave a pair, so only the others stay listed. SLOTS is a
	-- power of two, so a visit's slot is its low bits
	local viewFlags: buffer = view.flags
	local kinds: buffer = Kinds
	local positions: { vector } = grid.positions
	local slotBits: number = SLOTS - 1
	local listed: number = 0
	local ordered: boolean = true
	local enters: { number } = Store.tune.enters
	local leaves: { number } = Store.tune.leaves
	local outermost: number = Store.tune.bands - 1
	local past: boolean = Past.on
	local npcRangeSquared: number = Store.npcRangeSquared
	local npcNearSquared: number = Store.npcNearSquared
	local sleeperSquared: number = Store.sleeperSquared
	local leaveSquared: number = Store.leaveSquared
	local enterSquared: number = Store.enterSquared

	for index: number = 1, count do
		local slot: number
		local visit: number
		if covered then
			slot = buffer.readu16(walkOrder, index * 2)
			visit = index * SLOTS + slot
		else
			visit = visits[index]
			slot = bit32.band(visit, slotBits)
		end

		if slot == own then
			continue
		end

		local offset: vector = positions[slot + 1] - origin
		local squared: number = vector.dot(offset, offset)
		local kept: number = buffer.readu16(viewFlags, slot * 2)
		local kind: number = buffer.readu8(kinds, slot)
		local relevant: boolean
		local within: number = 0

		if kind == NPC then
			relevant = squared <= npcRangeSquared
			if squared <= npcNearSquared then
				within = 1
			end
		elseif kind == SLEEPER then
			relevant = squared <= sleeperSquared
		else
			if bit32.btest(kept, RELEVANT) then
				relevant = squared <= leaveSquared
			else
				relevant = squared <= enterSquared
			end

			-- The edges from the outermost in, up to the first it is outside: inside nearer than its enter, or still
			-- inside up to its leave when it was the run before
			local was: number = bit32.extract(kept, EDGES_AT, EDGES_WIDTH)
			for walked: number = 1, outermost do
				local edge: number = outermost - walked + 1
				if squared < enters[edge] or (walked <= was and squared <= leaves[edge]) then
					within = walked
				else
					break
				end
			end
		end

		-- Whether anti-ESP culls it is found afresh below, and a player still relevant after a run that held it culled
		-- is marked for its past, which only a reveal pending below keeps
		local flags: number = bit32.band(kept, bit32.bnot(RELEVANT + EDGES + CULLED))
		if relevant then
			flags = bit32.replace(bit32.bor(flags, RELEVANT), within, EDGES_AT, EDGES_WIDTH)

			if past and bit32.btest(kept, CULLED) and kind == PLAYER then
				flags = bit32.bor(flags, PAST)
			end
		end

		if flags ~= 0 then
			if listed > 0 and visit < visits[listed] then
				ordered = false
			end

			listed += 1
			visits[listed] = visit
			buffer.writeu16(viewFlags, slot * 2, flags)
		elseif kept ~= 0 then
			buffer.writeu16(viewFlags, slot * 2, 0)
		end
	end

	-- The rest in the walk's order, the order anti-ESP is asked in and new slots join the tracked list in
	trim(visits, listed)
	if not ordered then
		table.sort(visits)
	end

	if clocked then
		lapped(LAP.measure)
	end

	local viewGenerations: buffer = view.generations
	local viewKinds: buffer = view.kinds
	local places: buffer = view.places
	local lookSent: buffer = view.lookSent
	local heldSent: buffer = view.heldSent
	local generations: buffer = Generations
	local invisible: buffer = Invisible
	local lookVersions: buffer = LookVersions
	local heldVersions: buffer = HeldVersions
	local lookLives: buffer = LookLives
	local isHidden: (viewer: Viewer, slot: number) -> boolean = Ports.isHidden

	for index: number = 1, listed do
		local slot: number = bit32.band(visits[index], slotBits)
		local flags: number = buffer.readu16(viewFlags, slot * 2)
		local generation: number = buffer.readu8(generations, slot)
		local wanted: boolean = false
		if bit32.btest(flags, RELEVANT) and buffer.readu8(invisible, slot) ~= generation + 1 then
			if isHidden(viewer, slot) then
				flags = bit32.bor(flags, CULLED)
			else
				wanted = true
			end
		end

		-- A new life ends whatever the viewer held of the slot's last one, and its reveal replaces any hide
		if bit32.btest(flags, SENT + REVEAL + HIDE) and buffer.readu8(viewGenerations, slot) ~= generation then
			flags = bit32.band(flags, bit32.bnot(STRETCH))
		end

		-- Settle's two steady stretches run here, one still sent with its look's changes as restyle finds them and
		-- one still not sent, and every other goes through settle
		if
			wanted
			and not bit32.btest(flags, HIDE)
			and bit32.btest(flags, SENT + REVEAL)
			and buffer.readu8(viewKinds, slot) == buffer.readu8(kinds, slot)
		then
			buffer.writeu8(viewGenerations, slot, generation)

			local version: number = buffer.readu16(lookVersions, slot * 2)
			if version ~= buffer.readu16(lookSent, slot * 2) then
				buffer.writeu16(lookSent, slot * 2, version)

				if buffer.readu8(lookLives, slot) == generation + 1 then
					flags = bit32.bor(bit32.band(flags, bit32.bnot(LOOK_CARRIED)), LOOK)
				end
			end

			version = buffer.readu16(heldVersions, slot * 2)
			if version ~= buffer.readu16(heldSent, slot * 2) then
				buffer.writeu16(heldSent, slot * 2, version)
				flags = bit32.bor(bit32.band(flags, bit32.bnot(HELD_CARRIED)), HELD)
			end
		elseif not wanted and not bit32.btest(flags, HIDE + SENT) then
			flags = bit32.band(flags, bit32.bnot(REVEAL + VISIBILITY_CARRIED + LOOKS))
		else
			flags = settle(view, slot, flags, wanted, generation)
		end

		-- A culled run leaves no reveal pending, so one pending now after it is this run's, and only that reveal and its
		-- repeats until acknowledged carry the past
		if past and not bit32.btest(flags, REVEAL) then
			flags = bit32.band(flags, bit32.bnot(PAST))
		end

		if bit32.btest(flags, KEEP) and buffer.readu16(places, slot * 2) == 0 then
			track(view, slot)
		end

		buffer.writeu16(viewFlags, slot * 2, flags)
	end

	if clocked then
		lapped(LAP.settle)
	end
end

return Relevancy
