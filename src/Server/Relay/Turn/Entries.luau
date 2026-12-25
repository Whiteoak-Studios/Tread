--[[
    The entries a viewer's turn puts into its open block: each pending hide,
    each reveal with its look, its record and its past, and each footstep the
    viewer hears, logged so an acknowledgment clears it
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Parent.Codec.Block)
local Constants = require(script.Parent.Parent.Parent.Parent.Constants)
local Retire = require(script.Parent.Retire)
local Room = require(script.Parent.Room)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.Turn)
local Withheld = require(script.Parent.Withheld)

local SLOTS: number = Constants.SLOTS
local RECORD_BYTES: number = Constants.RECORD_BYTES
local REVEAL_BYTES: number = Constants.REVEAL_BYTES
local HIDE_BYTES: number = Constants.HIDE_BYTES
local FOOTSTEP_BYTES: number = Constants.FOOTSTEP_BYTES
local PAST_BYTES: number = Constants.PAST_BYTES
local DEPTH: number = Constants.CHANGE_DEPTH -- Relay runs of records the history keeps, so a baseline is 1 to 31 back
local WRAP: number = Constants.U16_VALUES -- The values a u16 wire number wraps through
local WORD_AT: number = 13 -- Where a record's state word sits, as Record writes it
local EPOCH_AT: number = 16 - Constants.EPOCH_BITS -- The word's top bits, its epoch parity

-- A target's record goes on each of this many band ticks after it stops changing
local REST_REPEATS: number = 3

-- What a viewer's acknowledgment can clear: the blocks it can still name and the pending entries and records they
-- carried, each logged as its slot times ENTRY_PARTS plus its part
local RING: number = 64
local LOG: number = 8192
local ENTRY_PARTS: number = 6
local VISIBILITY: number = 0 -- A reveal or a hide
local RECORD_PART: number = 5 -- A record, logged while records go as changes, a baseline once acknowledged

-- What a viewer holds for a slot, a bit each
local PAST: number = 2 ^ 1 -- The pending reveal is of a player its last run held culled, so it carries its past
local CULLED: number = 2 ^ 2 -- Relevant and hidden by anti-ESP this run, so its steps may be heard
local SENT: number = 2 ^ 3 -- Currently sent: from the tick its reveal is first carried until its hide is
local VISIBILITY_CARRIED: number = 2 ^ 6 -- The pending reveal or hide has ridden a block since it last changed
local LOOK: number = 2 ^ 7 -- The look pending
local HELD: number = 2 ^ 9 -- The held item pending

type Deltas = Types.Deltas
type Past = Types.Past
type Steps = Types.Steps
type View = Types.View
type World = Types.World

local KIND_CODES: { [string]: number } = Store.KIND_CODES
local PLAYER: number = KIND_CODES.Player

local World: World = Store.world
local Since: buffer = World.since
local Generations: buffer = World.generations
local Records: buffer = World.records
local Changed: buffer = World.changed
local Steps: Steps = Store.steps
local Deltas: Deltas = Store.deltas
local Past: Past = Store.past
local Out: Block.Block = Store.out

local fits: (view: View, bytes: number, count: number, budget: number) -> boolean = Room.fits
local lookBytes: (slot: number, flags: number) -> number = Withheld.lookBytes
local writeLook: (view: View, slot: number, flags: number) -> number = Withheld.writeLook

local Entries = {}

--[[
    Logs a pending entry under the view's newest block, which carries it or
    goes beside the withheld block that does, marking where it first rode
    since it last changed
--]]

local function carry(view: View, slot: number, part: number, flags: number, carried: number, from: buffer): number
	local sequence: number = view.newest
	if not bit32.btest(flags, carried) then
		buffer.writeu16(from, slot * 2, sequence)
		flags = bit32.bor(flags, carried)
	end

	local ring: number = (sequence % RING) * 2
	buffer.writeu16(view.log, (view.logHead % LOG) * 2, slot * ENTRY_PARTS + part)
	buffer.writeu16(view.ringCounts, ring, buffer.readu16(view.ringCounts, ring) + 1)
	view.logHead += 1

	return flags
end

-- The open block's hide entry at count, its table made the first time the block holds that many
local function hideEntry(count: number): Block.Hide
	local kept: Block.Hide? = Out.hides[count]
	if kept then
		return kept
	end

	local made: Block.Hide = { slot = 0, generation = 0, culled = false }
	Out.hides[count] = made

	return made
end

-- The open block's reveal entry at count, the same way
local function revealEntry(count: number): Block.Reveal
	local kept: Block.Reveal? = Out.reveals[count]
	if kept then
		return kept
	end

	local made: Block.Reveal = { slot = 0, generation = 0, kind = "Player" }
	Out.reveals[count] = made

	return made
end

--[[
    Puts a slot's record into the open block, which has room for it, whole
    for a base of 0 and otherwise as its change against that base, encoded
    this run, and times its next one from now. While records go as changes
    it is logged, so the block's acknowledgment makes it a baseline
--]]

local function writeRecord(view: View, slot: number, base: number)
	if base == 0 then
		local count: number = Out.recordCount + 1
		Out.records[count] = slot * RECORD_BYTES
		Out.recordCount = count
	else
		local entry: number = slot * DEPTH + base
		local count: number = Out.changeCount + 1
		Out.changeOffsets[count] = entry * RECORD_BYTES
		Out.changeLengths[count] = buffer.readu8(Deltas.lengths, entry)
		Out.changeCount = count
	end

	if Deltas.on then
		local ring: number = (view.newest % RING) * 2
		local ringCounts: buffer = view.ringCounts
		local logHead: number = view.logHead
		buffer.writeu16(view.log, (logHead % LOG) * 2, slot * ENTRY_PARTS + RECORD_PART)
		buffer.writeu16(ringCounts, ring, buffer.readu16(ringCounts, ring) + 1)
		view.logHead = logHead + 1
	end

	local lastRecord: buffer = view.lastRecord
	local repeats: buffer = view.repeats
	local last: number = buffer.readu32(lastRecord, slot * 4)
	if buffer.readu32(Changed, slot * 4) > last then
		buffer.writeu8(repeats, slot, REST_REPEATS)
	else
		local left: number = buffer.readu8(repeats, slot)
		if left > 0 then
			buffer.writeu8(repeats, slot, left - 1)
		end
	end

	local aims: buffer = view.aim
	local floors: buffer = view.floor
	buffer.writeu32(lastRecord, slot * 4, Store.runTick)
	buffer.writef32(aims, slot * 4, math.max(buffer.readf32(aims, slot * 4) - 1, 0))
	buffer.writef32(floors, slot * 4, math.max(buffer.readf32(floors, slot * 4) - 1, 0))
end

-- A slot's pending hide, inside the hard room, after which the viewer is no longer sent the character
function Entries.addHide(view: View, slot: number)
	if not fits(view, HIDE_BYTES, Out.hideCount, Store.hard) then
		return
	end

	local count: number = Out.hideCount + 1
	local hide: Block.Hide = hideEntry(count)
	local flags: number = buffer.readu16(view.flags, slot * 2)

	-- Each copy of a pending hide says whether anti-ESP hides the pair this run
	hide.slot = slot
	hide.generation = buffer.readu8(view.generations, slot)
	hide.culled = bit32.btest(flags, CULLED)
	Out.hideCount = count

	-- The viewer stops being sent the character the tick its hide is first carried
	Retire.note(view, slot, flags)
	flags = carry(view, slot, VISIBILITY, flags, VISIBILITY_CARRIED, view.visibilityFrom)
	buffer.writeu16(view.flags, slot * 2, bit32.band(flags, bit32.bnot(SENT)))
end

--[[
    How many of a slot's records from the runs before this one its reveal
    carries: each run back while the history's plane still holds that run,
    it was handed in that run with this life and kind, and its record has
    this run's epoch parity, up to PAST_RECORDS, through the first record
    at least the viewer's span of relay ticks old, and none DEPTH or more
--]]

local function pastOf(slot: number): number
	local runs: buffer = Deltas.runs
	local ticks: buffer = Deltas.ticks
	local history: buffer = World.history
	local first: number = math.max(buffer.readu32(Since, slot * 4), 1)
	local epoch: number = bit32.rshift(buffer.readu16(Records, slot * RECORD_BYTES + WORD_AT), EPOCH_AT)
	local current: number = Store.run
	local tickWire: number = Store.tickWire
	local count: number = 0

	for back: number = 1, Constants.PAST_RECORDS do
		local run: number = current - back
		local plane: number = run % DEPTH
		if run < first or buffer.readu32(runs, plane * 4) ~= run then
			break
		end

		local word: number = buffer.readu16(history, (plane * SLOTS + slot) * RECORD_BYTES + WORD_AT)
		local age: number = (tickWire - buffer.readu16(ticks, plane * 2)) % WRAP
		if bit32.rshift(word, EPOCH_AT) ~= epoch or age >= DEPTH then
			break
		end

		count = back
		if age >= Past.span then
			break
		end
	end

	return count
end

--[[
    A reveal, its look entry and its whole record, all in one block or not
    at all, and for a player anti-ESP had hidden, its past from the history
    while the soft room holds it all, or none in the hard room when that
    doesn't
--]]

function Entries.addReveal(view: View, slot: number)
	local flags: number = buffer.readu16(view.flags, slot * 2)
	local dressing: boolean = bit32.btest(flags, LOOK + HELD)
	local kind: number = buffer.readu8(view.kinds, slot)

	local bytes: number = REVEAL_BYTES + RECORD_BYTES
	if dressing then
		bytes += lookBytes(slot, flags)
	end

	local entries: number = math.max(Out.revealCount, Out.lookCount)
	local past: number = 0
	if bit32.btest(flags, PAST) and kind == PLAYER then
		past = pastOf(slot)
		if past > 0 and not fits(view, bytes + past * PAST_BYTES, entries, Store.soft) then
			past = 0
		end
	end

	if past == 0 and not fits(view, bytes, entries, Store.hard) then
		return
	end

	local count: number = Out.revealCount + 1
	local reveal: Block.Reveal = revealEntry(count)

	reveal.slot = slot
	reveal.generation = buffer.readu8(Generations, slot)
	reveal.kind = Block.KINDS[kind + 1]
	reveal.pastCount = nil
	reveal.pastAt = nil
	Out.revealCount = count

	-- Oldest first, each its age in relay ticks before the block's and its record as the history keeps it
	if past > 0 then
		local data: buffer = Past.data
		local at: number = Past.filled
		local run: number = Store.run
		local tickWire: number = Store.tickWire
		reveal.pastCount = past
		reveal.pastAt = at

		for back: number = past, 1, -1 do
			local plane: number = (run - back) % DEPTH
			buffer.writeu8(data, at, (tickWire - buffer.readu16(Deltas.ticks, plane * 2)) % WRAP)
			buffer.copy(data, at + 1, World.history, (plane * SLOTS + slot) * RECORD_BYTES, RECORD_BYTES)
			at += PAST_BYTES
		end

		Past.filled = at
	end

	if dressing then
		flags = writeLook(view, slot, flags)
	end

	writeRecord(view, slot, 0)

	-- The viewer is sent the character from the tick its reveal is first carried
	Retire.note(view, slot, flags)
	flags = carry(view, slot, VISIBILITY, flags, VISIBILITY_CARRIED, view.visibilityFrom)
	buffer.writeu16(view.flags, slot * 2, bit32.bor(flags, SENT))
end

-- A footstep's entry by its offset in the run's steps, inside the hard room
local function addFootstep(view: View, offset: number)
	if not fits(view, FOOTSTEP_BYTES, Out.footstepCount, Store.hard) then
		return
	end

	local count: number = Out.footstepCount + 1
	Out.footsteps[count] = offset
	Out.footstepCount = count
end

--[[
    Adds the run's footsteps from first to last, by their index in its
    steps, that the viewer hears: each of an enemy its flags hold culled and
    not sent this turn, inside the step's range of where it stands now
--]]

function Entries.listen(view: View, origin: vector, first: number, last: number)
	local viewFlags: buffer = view.flags
	local steps: Steps = Steps
	local stepSlots: buffer = steps.slots
	local stepKinds: buffer = steps.kinds
	local stepPlaces: { vector } = steps.places
	local earshot: { number } = Store.earshot

	for index: number = first, last do
		local slot: number = buffer.readu16(stepSlots, index * 2)
		local flags: number = buffer.readu16(viewFlags, slot * 2)

		if bit32.btest(flags, CULLED) and not bit32.btest(flags, SENT) then
			local offset: vector = stepPlaces[index + 1] - origin
			if vector.dot(offset, offset) <= earshot[buffer.readu8(stepKinds, index)] then
				addFootstep(view, index * FOOTSTEP_BYTES)
			end
		end
	end
end

return Entries
