--[[
    Each run's lifecycle the front calls: start, the footstep buffers' room,
    the Invisible marks hush keeps, the run begin starts, and the bodies file
    puts in their kind's cells
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Parent.Codec.Block)
local Constants = require(script.Parent.Parent.Parent.Parent.Constants)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.Turn)

local SLOTS: number = Constants.SLOTS
local RECORD_BYTES: number = Constants.RECORD_BYTES
local FOOTSTEP_BYTES: number = Constants.FOOTSTEP_BYTES
local DEPTH: number = Constants.CHANGE_DEPTH -- Relay runs of records the history keeps, so a baseline is 1 to 31 back

-- How often a still target's record goes, so a lost last update freezes a pose for at most that long
local STILL_SECONDS: number = 1

type Carry = Types.Carry
type Cells = Types.Cells
type Clock = Types.Clock
type Deltas = Types.Deltas
type Grid = Types.Grid
type Past = Types.Past
type Ports = Types.Ports
type Settings = Types.Settings
type Steps = Types.Steps
type Tuning = Types.Tuning
type World = Types.World

local World: World = Store.world
local Generations: buffer = World.generations
local Kinds: buffer = World.kinds
local Invisible: buffer = World.invisible
local Steps: Steps = Store.steps
local Carry: Carry = Store.carry
local Deltas: Deltas = Store.deltas
local Past: Past = Store.past
local Clock: Clock = Store.clock
local Ports: Ports = Store.ports

local Lifecycle = {}

--[[
    Starts the core with the settings the front worked out and the ports it
    calls out through, and makes each kind's cells and, while records go as
    changes, the history and the changes' cache. It runs once
--]]

function Lifecycle.start(settings: Settings, ports: Ports)
	Ports.send = ports.send
	Ports.sendWithheld = ports.sendWithheld
	Ports.heard = ports.heard
	Ports.traffic = ports.traffic
	Ports.isHidden = ports.isHidden
	Ports.valid = ports.valid
	Ports.observing = ports.observing
	Ports.observes = ports.observes
	Ports.relayed = ports.relayed
	Ports.withheld = ports.withheld

	-- Each kind's cells are as wide as its reach, so more turns cover every occupied cell and skip the sort, but the
	-- sleepers' are half sleepers.radius, as the bodies their narrower cells skip outweigh that sort. None is so
	-- small that the play area holds more of them than there are slots
	local bound: number = Constants.PLAY_BOUND
	local smallest: number = 2 * bound / math.sqrt(SLOTS)
	local grid: Grid = Store.radii.grid

	for index: number, kind: Block.Kind in Block.KINDS do
		local radius: number = settings.leave
		if kind == "Npc" then
			radius = settings.npcs
		elseif kind == "Sleeper" then
			radius = settings.sleepers
		end

		local size: number = math.max(kind == "Sleeper" and radius / 2 or radius, smallest)
		local across: number = math.ceil(2 * bound / size)
		grid.cells[index] = {
			radius = radius,
			size = size,
			across = across,
			heads = buffer.create(across * across * 2),
			tails = buffer.create(across * across * 2),
			westmost = across,
			eastmost = -1,
			southmost = across,
			northmost = -1,
			west = 0,
			east = -1,
			south = 0,
			north = -1,
		}
	end

	Store.relayRate = settings.relayRate
	Store.stillTicks = STILL_SECONDS * Store.relayRate
	Store.radii = {
		enter = settings.enter,
		leave = settings.leave,
		sleepers = settings.sleepers,
		npcs = settings.npcs,
		grid = grid,
	}
	Store.outOfViewRate = settings.outOfView
	Store.weightNear = settings.weightNear
	Store.weightFar = settings.weightFar
	Store.weightShooter = settings.weightShooter
	Store.weightCone = settings.weightCone
	Store.shotRate = settings.shotRate
	Store.soft = settings.soft
	Store.hard = settings.hard
	Store.npcNearSquared = settings.npcNearSquared
	Store.npcFarRate = settings.npcFarRate
	Store.earshot = settings.earshot
	Clock.on = settings.clocks == true

	-- The history and the changes' cache, about 4.6 MiB made once, only while records go as changes
	if settings.changes then
		Deltas.on = true
		World.history = buffer.create(DEPTH * SLOTS * RECORD_BYTES)
		Deltas.encoded = buffer.create(SLOTS * DEPTH * RECORD_BYTES)
		Deltas.stamps = buffer.create(SLOTS * DEPTH * 4)
		Deltas.lengths = buffer.create(SLOTS * DEPTH)
	end

	-- A reveal's past comes from the history, which only records as changes keep
	Past.on = settings.past == true and Deltas.on
	Past.delayMin = settings.delayMin
	Past.delayMax = settings.delayMax
end

--[[
    Makes the run's footstep buffers hold at least count steps, keeping the
    steps they hold, at least doubling them whenever they grow
--]]

function Lifecycle.room(count: number)
	local steps: Steps = Steps
	if count <= steps.capacity then
		return
	end

	local capacity: number = math.max(count, steps.capacity * 2)
	local slots: buffer = buffer.create(capacity * 2)
	local kinds: buffer = buffer.create(capacity)
	local data: buffer = buffer.create(capacity * FOOTSTEP_BYTES)

	buffer.copy(slots, 0, steps.slots)
	buffer.copy(kinds, 0, steps.kinds)
	buffer.copy(data, 0, steps.data)

	steps.capacity = capacity
	steps.slots = slots
	steps.kinds = kinds
	steps.data = data
end

--[[
    Keeps the Invisible marks as the run begun last has them, once, before
    the first mark changes after it: the front's setInvisible and a
    worker's hand-in change them between runs, and the next run's begin
    judges the steps it carries from that run by that run's own marks
--]]

function Lifecycle.hush()
	if Carry.hushed ~= Store.run then
		Carry.hushed = Store.run
		buffer.copy(Carry.marks, 0, Invisible)
	end
end

--[[
    Begins a run: its count, its relay tick unwrapped, the relay ticks since
    the run before, the tick its blocks carry and its bands, which its turns
    read as the table stands, its turns' clocks from 0 while they are on,
    and while records go as changes, the history's plane its records go in.
    With carry, a turn this run follows a run its viewer was left, so the
    run before's footsteps, still in the buffers, are kept for file, but
    for each that fell while its slot's life was Invisible, which no one
    hears

    @ carry | whether to keep them, false or nil to keep none
--]]

function Lifecycle.begin(run: number, tick: number, elapsed: number, wire: number, tuning: Tuning, carry: boolean?)
	Store.run = run
	Store.runTick = tick
	Store.elapsed = elapsed
	Store.tickWire = wire
	Store.tune = tuning

	if Clock.on then
		buffer.fill(Clock.laps, 0, 0)
	end

	Steps.carried = 0
	Carry.count = 0
	if carry then
		local count: number = Steps.count
		if count > Carry.capacity then
			Carry.capacity = count
			Carry.slots = buffer.create(count * 2)
			Carry.kinds = buffer.create(count)
			Carry.lives = buffer.create(count)
			Carry.bodies = buffer.create(count)
			Carry.data = buffer.create(count * FOOTSTEP_BYTES)
		end

		-- The world still holds the run before's lives and kinds, and its Invisible marks too unless one changed since
		-- that run began, when hush kept them
		local marks: buffer = Carry.hushed == run - 1 and Carry.marks or Invisible
		local stepSlots: buffer = Steps.slots
		local kept: number = 0

		for index: number = 0, count - 1 do
			local slot: number = buffer.readu16(stepSlots, index * 2)
			local life: number = buffer.readu8(Generations, slot)

			if buffer.readu8(marks, slot) ~= life + 1 then
				buffer.writeu16(Carry.slots, kept * 2, slot)
				buffer.writeu8(Carry.kinds, kept, buffer.readu8(Steps.kinds, index))
				buffer.writeu8(Carry.lives, kept, life)
				buffer.writeu8(Carry.bodies, kept, buffer.readu8(Kinds, slot))
				buffer.copy(Carry.data, kept * FOOTSTEP_BYTES, Steps.data, index * FOOTSTEP_BYTES, FOOTSTEP_BYTES)
				kept += 1
				Carry.places[kept] = Steps.places[index + 1]
			end
		end

		Carry.count = kept
	end

	-- The plane names the run and its tick for every change against its records
	if Deltas.on then
		local plane: number = run % DEPTH
		buffer.writeu32(Deltas.runs, plane * 4, run)
		buffer.writeu16(Deltas.ticks, plane * 2, wire)
	end
end

--[[
    Files each of the count bodies the front walked this run in its cell's
    list in its kind's cells, in the order the states were walked, which
    each turn keeps, held to the grid's edges, and a NaN place to its first
    cell, since a turn finds that inside no radius. The footsteps begin
    kept go past this run's, as its carried steps, each whose slot holds
    the life and kind it fell in, so a viewer's flags this run judge the
    body that took it. A slot absent this run still holds its last life and
    kind, so its steps go past too, unheard, since it is culled from no one.
    The run is then the one filed
--]]

function Lifecycle.file(count: number)
	local carried: number = Carry.count
	if carried > 0 then
		local from: number = Steps.count
		Lifecycle.room(from + carried)

		local stepSlots: buffer = Steps.slots
		local stepKinds: buffer = Steps.kinds
		local stepData: buffer = Steps.data
		local at: number = from

		for index: number = 0, carried - 1 do
			local slot: number = buffer.readu16(Carry.slots, index * 2)

			if
				buffer.readu8(Generations, slot) == buffer.readu8(Carry.lives, index)
				and buffer.readu8(Kinds, slot) == buffer.readu8(Carry.bodies, index)
			then
				buffer.writeu16(stepSlots, at * 2, slot)
				buffer.writeu8(stepKinds, at, buffer.readu8(Carry.kinds, index))
				buffer.copy(stepData, at * FOOTSTEP_BYTES, Carry.data, index * FOOTSTEP_BYTES, FOOTSTEP_BYTES)
				at += 1
				Steps.places[at] = Carry.places[index + 1]
			end
		end

		Steps.carried = at - from
	end

	local grid: Grid = Store.radii.grid
	local positions: { vector } = grid.positions
	local walkOrder: buffer = grid.walk
	local bound: number = Constants.PLAY_BOUND

	for _, cells: Cells in grid.cells do
		buffer.fill(cells.heads, 0, 0)
		cells.westmost = cells.across
		cells.eastmost = -1
		cells.southmost = cells.across
		cells.northmost = -1
		cells.east = -1
		cells.north = -1
	end

	for order: number = 1, count do
		local slot: number = buffer.readu16(walkOrder, order * 2)
		local position: vector = positions[slot + 1]

		local cells: Cells = grid.cells[buffer.readu8(Kinds, slot) + 1]
		local size: number = cells.size
		local across: number = cells.across
		local column: number = (position.x + bound) // size
		local row: number = (position.z + bound) // size
		column = column >= 0 and math.min(column, across - 1) or 0
		row = row >= 0 and math.min(row, across - 1) or 0

		local cell: number = (row * across + column) * 2
		if buffer.readu16(cells.heads, cell) == 0 then
			buffer.writeu16(cells.heads, cell, slot + 1)
		else
			buffer.writeu16(grid.following, buffer.readu16(cells.tails, cell) * 2, slot + 1)
		end

		buffer.writeu16(cells.tails, cell, slot)
		buffer.writeu16(grid.following, slot * 2, 0)
		buffer.writeu16(grid.columns, slot * 2, column)
		buffer.writeu16(grid.rows, slot * 2, row)
		buffer.writeu16(grid.orders, slot * 2, order)

		if column < cells.westmost then
			cells.westmost = column
		end

		if column > cells.eastmost then
			cells.eastmost = column
		end

		if row < cells.southmost then
			cells.southmost = row
		end

		if row > cells.northmost then
			cells.northmost = row
		end
	end

	grid.count = count
	Carry.filed = Store.run
end

-- The run Turn.file last filed, whose footsteps the buffers hold, 0 before the first
function Lifecycle.filed(): number
	return Carry.filed
end

return Lifecycle
