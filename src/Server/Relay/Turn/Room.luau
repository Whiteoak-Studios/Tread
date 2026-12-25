--[[
    The block being filled for the viewer whose turn it is: its opening, its
    send to the viewer and its watchers, the room its tick has left under a
    budget, and the band ticks' records placed inside that room
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Parent.Codec.Block)
local Change = require(script.Parent.Parent.Parent.Parent.Codec.Change)
local Constants = require(script.Parent.Parent.Parent.Parent.Constants)
local Delivery = require(script.Parent.Delivery)
local Exact = require(script.Parent.Exact)
local Schedule = require(script.Parent.Schedule)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.Turn)
local Viewers = require(script.Parent.Viewers)

local SLOTS: number = Constants.SLOTS
local RECORD_BYTES: number = Constants.RECORD_BYTES
local BLOCK_BYTES: number = Constants.MAX_RELAY_BYTES
local HEADER_BYTES: number = Constants.RELAY_HEADER_BYTES
local DEPTH: number = Constants.CHANGE_DEPTH -- Relay runs of records the history keeps, so a baseline is 1 to 31 back
local WRAP: number = Constants.U16_VALUES -- The values a u16 wire number wraps through
local SEQUENCES: number = WRAP - Constants.FIRST_SEQUENCE -- A viewer's sequences run 1 to 65,535, so 0 still means none
local SECTION_LIMIT: number = Constants.MAX_SECTION_ENTRIES -- The most entries a block's u8 counts hold
local FRAME_BYTES: number = 3 -- Volt's event id and the buffer's u16 length in front of each block it sends

-- A target's record goes on each of this many band ticks after it stops changing
local REST_REPEATS: number = 3

-- What a viewer's acknowledgment can clear: the blocks it can still name and the pending entries and records they
-- carried, each logged as its slot times ENTRY_PARTS plus its part
local RING: number = 64
local LOG: number = 8192
local ENTRY_PARTS: number = 6
local RECORD_PART: number = 5 -- A record, logged while records go as changes, a baseline once acknowledged

type Deltas = Types.Deltas
type Key = Types.Key
type Past = Types.Past
type Ports = Types.Ports
type Steps = Types.Steps
type View = Types.View
type World = Types.World

local World: World = Store.world
local Records: buffer = World.records
local Changed: buffer = World.changed
local Steps: Steps = Store.steps
local Deltas: Deltas = Store.deltas
local Past: Past = Store.past
local Out: Block.Block = Store.out
local Recipients: { Key } = Store.recipients
local Ports: Ports = Store.ports

local ahead: (a: number, b: number) -> boolean = Schedule.ahead
local trim: <T>(list: { T }, count: number) -> () = Viewers.trim

-- What the open block's tick may still take
local Open: boolean = false
local Filled: number = 0 -- The open block's bytes
local Spent: number = 0 -- The viewer's bytes this tick, framing included
local Used: number? = nil -- Volt's count of its bytes over the last second, nil until its turn first needs room
local RecordsSent: number = 0 -- The records the band ticks' lists placed in a block, since start
local RecordsCut: number = 0 -- And those a viewer's room left out

local Room = {}

-- Opens a viewer's next block of the tick, with the ring entry its recipients' acknowledgments will name
local function open(view: View)
	local sequence: number = view.sequence
	local ring: number = sequence % RING

	view.sequence = sequence % SEQUENCES + Constants.FIRST_SEQUENCE
	view.newest = sequence
	Store.copied = true

	Out.sequence = sequence
	Out.tick = Store.tickWire
	Out.revealCount = 0
	Out.hideCount = 0
	Out.lookCount = 0
	Out.footstepCount = 0
	Out.recordCount = 0
	Out.changeCount = 0
	Out.footstepData = Steps.data
	Out.recordData = Records
	Out.changeData = Deltas.encoded
	Out.pastData = Past.data
	Past.filled = 0

	buffer.writeu32(view.ringSequences, ring * 4, sequence + 1)
	buffer.writeu32(view.ringRuns, ring * 4, Store.run)
	buffer.writef64(view.ringStarts, ring * 8, view.logHead)
	buffer.writeu16(view.ringCounts, ring * 2, 0)
	buffer.writeu32(view.ringOwed, ring * 4, Store.recipientMask)

	Open = true
	Filled = HEADER_BYTES
	Spent += HEADER_BYTES + FRAME_BYTES
end

--[[
    Writes the open block into the buffer of its exact length and sends it
    to its viewer and every watcher at once. While a sink observes one of
    them, the taps are handed it with each change expanded to the whole
    record it decodes to, its slot's record this run, so a clip never
    needs a baseline and its block may pass 896 B
--]]

local function flush()
	if not Open then
		return
	end

	Open = false

	local data: buffer = Exact(Filled)
	if Block.write(Out, data) ~= Filled then
		error("A relay block wrote other than the bytes the relay counted for it")
	end

	Ports.send(Recipients, data)

	-- Only a block whose recipients a sink observes goes in a frame, so only such a block's changes are expanded
	local observing: boolean = Ports.observing()
	if observing and Out.changeCount == 0 then
		Ports.relayed(Recipients, Store.recipientCount, Out, data)
	elseif observing and Ports.observes(Recipients, Store.recipientCount) then
		local tapped: Block.Block = Deltas.tapped
		local records: { number } = tapped.records
		local count: number = Out.recordCount
		local length: number = Filled

		table.move(Out.records, 1, count, 1, records)

		for index: number = 1, Out.changeCount do
			count += 1
			records[count] = (buffer.readu16(Out.changeData, Out.changeOffsets[index]) % SLOTS) * RECORD_BYTES
			length += RECORD_BYTES - Out.changeLengths[index]
		end

		tapped.sequence = Out.sequence
		tapped.tick = Out.tick
		tapped.revealCount = Out.revealCount
		tapped.reveals = Out.reveals
		tapped.pastData = Out.pastData
		tapped.hideCount = Out.hideCount
		tapped.hides = Out.hides
		tapped.lookCount = Out.lookCount
		tapped.looks = Out.looks
		tapped.footstepCount = Out.footstepCount
		tapped.footsteps = Out.footsteps
		tapped.footstepData = Out.footstepData
		tapped.recordCount = count
		tapped.recordData = Records

		-- The sent block's buffer may be this one, which Volt has already copied
		local expanded: buffer = Exact(length)
		if Block.write(tapped, expanded, Constants.TAP_BLOCK_BYTES) ~= length then
			error("A tap block wrote other than the bytes the relay counted for it")
		end

		Ports.relayed(Recipients, Store.recipientCount, tapped, expanded)
	end

	Ports.heard(Recipients, Store.recipientCount, Out.sequence)
end
Room.flush = flush

--[[
    Makes room for an entry of bytes in a section holding count entries:
    in the open block, or a fresh one when it would pass 896 B or its count,
    so long as the viewer's tick stays inside its room under a budget in
    bytes a second, Hard for what is owed and Soft for the rest. False
    leaves both as they were
--]]

local function fits(view: View, bytes: number, count: number, budget: number): boolean
	local fresh: boolean = not Open or Filled + bytes > BLOCK_BYTES or count >= SECTION_LIMIT
	local cost: number = bytes
	if fresh then
		cost += HEADER_BYTES + FRAME_BYTES
	end

	-- A tick's room is its share of the budget and never more than the last second left, Volt's count of which is
	-- read the first time the turn needs room
	local used: number = Used or Ports.traffic(view.key)
	Used = used

	if Spent + cost > math.min(budget / Store.relayRate, budget - used) then
		return false
	end

	if fresh then
		flush()
		open(view)
	end

	Filled += bytes
	Spent += bytes

	return true
end
Room.fits = fits

--[[
    Places a list's records inside the tick's room under a budget, as fits
    finds it, highest in the queue first when they can't all fit, each whole
    or as its change, prepared first so the sort knows their sizes, and
    stops at the first that doesn't fit. Those left keep at most one band
    tick owed. An empty list needs no room
--]]

function Room.placeRecords(view: View, list: { number }, count: number, budget: number)
	trim(list, count)
	if count == 0 then
		return
	end

	local on: boolean = Deltas.on
	local run: number = Store.run
	local runTick: number = Store.runTick
	local tickWire: number = Store.tickWire
	local baseRuns: buffer = view.baseRuns
	local baseFloor: number = view.baseFloor
	local runs: buffer = Deltas.runs
	local ticks: buffer = Deltas.ticks
	local stamps: buffer = Deltas.stamps
	local lengths: buffer = Deltas.lengths
	local bases: buffer = Deltas.bases
	local wholes: number, changeBytes: number = 0, 0

	-- Each record's base as a change this run, 0 for whole: its baseline is the newest record of its life every
	-- recipient of the view acknowledged from the view's floor on, 1 to 31 relay ticks back, and its change is encoded
	-- once a run for each slot and base, so every view sharing that baseline copies the same bytes. X or Z moved past
	-- what a change holds sends it whole
	for index: number = 1, count do
		local slot: number = list[index]
		local base: number = 0
		local baseRun: number = 0
		if on then
			baseRun = buffer.readu32(baseRuns, slot * 4)
		end

		local plane: number = baseRun % DEPTH
		if
			baseRun ~= 0
			and baseRun >= baseFloor
			and run - baseRun < DEPTH
			and buffer.readu32(runs, plane * 4) == baseRun
		then
			local back: number = (tickWire - buffer.readu16(ticks, plane * 2)) % WRAP
			local entry: number = slot * DEPTH + back

			if back >= 1 and back < DEPTH then
				if buffer.readu32(stamps, entry * 4) ~= run then
					local baseline: number = (plane * SLOTS + slot) * RECORD_BYTES
					local length: number = Change.write(
						Records,
						slot * RECORD_BYTES,
						World.history,
						baseline,
						back,
						Deltas.encoded,
						entry * RECORD_BYTES
					)

					buffer.writeu32(stamps, entry * 4, run)
					buffer.writeu8(lengths, entry, length)
				end

				if buffer.readu8(lengths, entry) ~= 0 then
					base = back
				end
			end
		end

		buffer.writeu8(bases, slot, base)

		if base == 0 then
			wholes += 1
		else
			changeBytes += buffer.readu8(lengths, slot * DEPTH + base)
		end
	end

	local used: number = Used or Ports.traffic(view.key)
	local room: number = math.min(budget / Store.relayRate, budget - used)
	Used = used

	local blocks: number = wholes // Constants.MAX_RELAY_RECORDS + changeBytes // (BLOCK_BYTES - HEADER_BYTES) + 1
	if Spent + wholes * RECORD_BYTES + changeBytes + blocks * (HEADER_BYTES + FRAME_BYTES) > room then
		table.sort(list, ahead)
	end

	local records: { number } = Out.records
	local changeOffsets: { number } = Out.changeOffsets
	local changeLengths: { number } = Out.changeLengths
	local log: buffer = view.log
	local ringCounts: buffer = view.ringCounts
	local lastRecord: buffer = view.lastRecord
	local repeats: buffer = view.repeats
	local aims: buffer = view.aim
	local floors: buffer = view.floor
	local before: number = RecordsCut

	-- Whiteoak TODO: placing stops at the first record that doesn't fit, though a smaller change later in the queue
	-- could have; skip on to the next that fits, a pass over the rest, once G4 shows records cut beside unused room
	for index: number = 1, count do
		local slot: number = list[index]
		local base: number = buffer.readu8(bases, slot)
		local entry: number = slot * DEPTH + base
		local bytes: number = RECORD_BYTES
		if base ~= 0 then
			bytes = buffer.readu8(lengths, entry)
		end

		-- Room in the open block is taken as fits takes it, and only a fresh block or a refusal goes through fits
		if Open and Filled + bytes <= BLOCK_BYTES and Spent + bytes <= room then
			Filled += bytes
			Spent += bytes
		elseif not fits(view, bytes, 0, budget) then
			RecordsCut += count - index + 1
			break
		end

		-- Each goes in as writeRecord puts a reveal's in: whole or as its change, logged while records go as
		-- changes, and its next one timed from now
		if base == 0 then
			local placed: number = Out.recordCount + 1
			records[placed] = slot * RECORD_BYTES
			Out.recordCount = placed
		else
			local placed: number = Out.changeCount + 1
			changeOffsets[placed] = entry * RECORD_BYTES
			changeLengths[placed] = bytes
			Out.changeCount = placed
		end

		if on then
			local ring: number = (view.newest % RING) * 2
			local logHead: number = view.logHead
			buffer.writeu16(log, (logHead % LOG) * 2, slot * ENTRY_PARTS + RECORD_PART)
			buffer.writeu16(ringCounts, ring, buffer.readu16(ringCounts, ring) + 1)
			view.logHead = logHead + 1
		end

		local last: number = buffer.readu32(lastRecord, slot * 4)
		if buffer.readu32(Changed, slot * 4) > last then
			buffer.writeu8(repeats, slot, REST_REPEATS)
		else
			local left: number = buffer.readu8(repeats, slot)
			if left > 0 then
				buffer.writeu8(repeats, slot, left - 1)
			end
		end

		buffer.writeu32(lastRecord, slot * 4, runTick)
		buffer.writef32(aims, slot * 4, math.max(buffer.readf32(aims, slot * 4) - 1, 0))
		buffer.writef32(floors, slot * 4, math.max(buffer.readf32(floors, slot * 4) - 1, 0))
		RecordsSent += 1
	end

	-- The list tells a floor from a fill even when the two budgets are equal
	if Delivery.on then
		local cut: number = RecordsCut - before
		if list == Store.lists.floors then
			Delivery.floorPlaced += count - cut
			Delivery.floorCut += cut
		else
			Delivery.fillPlaced += count - cut
			Delivery.fillCut += cut
		end
	end

	for index: number = 1, count do
		local slot: number = list[index]
		if buffer.readu32(lastRecord, slot * 4) ~= runTick then
			buffer.writef32(aims, slot * 4, math.min(buffer.readf32(aims, slot * 4), 1))
			buffer.writef32(floors, slot * 4, math.min(buffer.readf32(floors, slot * 4), 1))
		end
	end
end

-- Starts a viewer's tick with nothing spent, its traffic read the first time it needs room
function Room.reset()
	Used = nil
	Spent = 0
end

-- The records the band ticks' lists placed in a block since start, and those a viewer's room left out
function Room.placed(): (number, number)
	return RecordsSent, RecordsCut
end

return Room
