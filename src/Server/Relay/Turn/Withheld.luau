--[[
    Look entries, in a viewer's own block or in the withheld block a watched
    target's moderators get, and that withheld block: each culled player the
    target is not sent, at its band's rate, to the watchers alone
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Parent.Codec.Block)
local Constants = require(script.Parent.Parent.Parent.Parent.Constants)
local Exact = require(script.Parent.Exact)
local Room = require(script.Parent.Room)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.Turn)

local RECORD_BYTES: number = Constants.RECORD_BYTES
local BLOCK_BYTES: number = Constants.MAX_RELAY_BYTES
local HEADER_BYTES: number = Constants.RELAY_HEADER_BYTES
local MAX_LOOK: number = Constants.MAX_LOOK
local MAX_HELD: number = Constants.MAX_HELD
local SECTION_LIMIT: number = Constants.MAX_SECTION_ENTRIES -- The most entries a block's u8 counts hold

-- What a viewer's acknowledgment can clear: the blocks it can still name and the pending entries and records they
-- carried, each logged as its slot times ENTRY_PARTS plus its part
local RING: number = 64
local LOG: number = 8192
local ENTRY_PARTS: number = 6
local LOOK_PART: number = 1
local HELD_PART: number = 2
local WITHHELD_LOOK_PART: number = 3 -- A withheld character's look, which rides the withheld block beside the copy
local WITHHELD_HELD_PART: number = 4

-- What a viewer holds for a slot, a bit each but the last three, which count the band edges the slot is inside
local CULLED: number = 2 ^ 2 -- Relevant and hidden by anti-ESP this run, so its steps may be heard
local SENT: number = 2 ^ 3 -- Currently sent: from the tick its reveal is first carried until its hide is
local LOOK: number = 2 ^ 7 -- The look pending
local LOOK_CARRIED: number = 2 ^ 8
local HELD: number = 2 ^ 9 -- The held item pending
local HELD_CARRIED: number = 2 ^ 10
local EDGES_AT: number = 13 -- The first of the edge count's bits
local EDGES_WIDTH: number = 3 -- Its bits, which count up to Constants.MAX_BANDS less 1 edges

-- What a watched target's withheld block holds for a slot, a bit each
local WITHHELD: number = 2 ^ 0 -- A culled player the target is not sent, which its watchers get
local WITHHELD_LOOK: number = 2 ^ 1 -- Its look pending for the watchers
local WITHHELD_LOOK_CARRIED: number = 2 ^ 2
local WITHHELD_HELD: number = 2 ^ 3 -- Its held item pending for them
local WITHHELD_HELD_CARRIED: number = 2 ^ 4

type Key = Types.Key
type Ports = Types.Ports
type View = Types.View
type Withheld = Types.Withheld
type World = Types.World

local KIND_CODES: { [string]: number } = Store.KIND_CODES
local PLAYER: number = KIND_CODES.Player

local World: World = Store.world
local Generations: buffer = World.generations
local Kinds: buffer = World.kinds
local Unparked: buffer = World.unparked
local Records: buffer = World.records
local Looks: buffer = World.looks
local LookLengths: buffer = World.lookLengths
local LookVersions: buffer = World.lookVersions
local LookLives: buffer = World.lookLives
local Helds: buffer = World.helds
local HeldLengths: buffer = World.heldLengths
local HeldVersions: buffer = World.heldVersions
local Out: Block.Block = Store.out
local Recipients: { Key } = Store.recipients
local Watchers: { Key } = Store.watchers
local Ports: Ports = Store.ports

local fits: (view: View, bytes: number, count: number, budget: number) -> boolean = Room.fits
local flush: () -> () = Room.flush

-- The withheld block being filled for the viewer whose turn it is, which takes nothing of its budget
local WithheldOut: Block.Block = Block.new()
local WithheldOpen: boolean = false
local WithheldFilled: number = 0
local WithheldRecords: { number } = {}
local WithheldLooks: { number } = {}

local Withheld = {}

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

-- The bytes a look entry takes with the parts named present
local function entryBytes(slot: number, look: boolean, held: boolean): number
	local bytes: number = Constants.LOOK_ENTRY_BYTES

	if look then
		bytes += Constants.PREFIX_BYTES + buffer.readu8(LookLengths, slot)
	end

	if held then
		bytes += Constants.PREFIX_BYTES + buffer.readu8(HeldLengths, slot)
	end

	return bytes
end

-- The bytes a look entry takes with the parts pending
local function lookBytes(slot: number, flags: number): number
	return entryBytes(slot, bit32.btest(flags, LOOK), bit32.btest(flags, HELD))
end
Withheld.lookBytes = lookBytes

-- A block's look entry at count, its table made the first time the block holds that many, as are the others
local function lookEntry(block: Block.Block, count: number): Block.Look
	local kept: Block.Look? = block.looks[count]
	if kept then
		return kept
	end

	local made: Block.Look = {
		slot = 0,
		generation = 0,
		look = false,
		lookData = Looks,
		lookAt = 0,
		lookLength = 0,
		held = false,
		heldData = Helds,
		heldAt = 0,
		heldLength = 0,
	}
	block.looks[count] = made

	return made
end

-- Puts a slot's look entry with the parts named into a block, which has room for it
local function fillLook(block: Block.Block, slot: number, look: boolean, held: boolean)
	local count: number = block.lookCount + 1
	local entry: Block.Look = lookEntry(block, count)

	entry.slot = slot
	entry.generation = buffer.readu8(Generations, slot)
	entry.look = look
	entry.lookData = Looks
	entry.lookAt = slot * MAX_LOOK
	entry.lookLength = buffer.readu8(LookLengths, slot)
	entry.held = held
	entry.heldData = Helds
	entry.heldAt = slot * MAX_HELD
	entry.heldLength = buffer.readu8(HeldLengths, slot)
	block.lookCount = count
end

-- Puts a look entry with the parts pending into the open block, which has room for it
local function writeLook(view: View, slot: number, flags: number): number
	local look: boolean = bit32.btest(flags, LOOK)
	local held: boolean = bit32.btest(flags, HELD)
	fillLook(Out, slot, look, held)

	if look then
		flags = carry(view, slot, LOOK_PART, flags, LOOK_CARRIED, view.lookFrom)
	end

	if held then
		flags = carry(view, slot, HELD_PART, flags, HELD_CARRIED, view.heldFrom)
	end

	return flags
end
Withheld.writeLook = writeLook

-- A slot's pending look entry, inside the hard room
function Withheld.addLook(view: View, slot: number)
	local flags: number = buffer.readu16(view.flags, slot * 2)
	if fits(view, lookBytes(slot, flags), Out.lookCount, Store.hard) then
		buffer.writeu16(view.flags, slot * 2, writeLook(view, slot, flags))
	end
end

-- Whether a slot's look is set for its current life
local function dressed(slot: number): boolean
	return buffer.readu8(LookLives, slot) == buffer.readu8(Generations, slot) + 1
end

-- Whether a part's version moved on since it was last given out, marking the latest given
local function moved(sent: buffer, versions: buffer, slot: number): boolean
	local version: number = buffer.readu16(versions, slot * 2)
	if version == buffer.readu16(sent, slot * 2) then
		return false
	end

	buffer.writeu16(sent, slot * 2, version)

	return true
end

-- Sends the open withheld block to the watchers alone
local function sendWithheld()
	if not WithheldOpen then
		return
	end

	WithheldOpen = false

	local data: buffer = Exact(WithheldFilled)
	if Block.write(WithheldOut, data) ~= WithheldFilled then
		error("A withheld block wrote other than the bytes the relay counted for it")
	end

	Ports.sendWithheld(Watchers, data)

	-- The target whose turn it is, whose withheld records these are
	if Ports.observing() then
		Ports.withheld(Recipients[1], WithheldOut, data)
	end
end

-- Makes room for an entry of bytes in a withheld block section holding count, in a fresh block once it would pass
-- 896 B or its count
local function keep(bytes: number, count: number, sequence: number)
	if not WithheldOpen or WithheldFilled + bytes > BLOCK_BYTES or count >= SECTION_LIMIT then
		sendWithheld()

		WithheldOut.sequence = sequence
		WithheldOut.tick = Store.tickWire
		WithheldOut.lookCount = 0
		WithheldOut.recordCount = 0
		WithheldOut.recordData = Records
		WithheldOpen = true
		WithheldFilled = HEADER_BYTES
	end

	WithheldFilled += bytes
end

--[[
    The watched target's withheld block: each culled player it is not sent,
    never an NPC or an Invisible or Parked one, nor a teammate, since
    anti-ESP never hides one. Each goes at its band's aim rate from the
    target every band tick, changed or not, with its look while pending,
    outside the target's budget and to the watchers alone. It carries the
    sequence of the run's last copy, so a look entry clears once the
    acknowledgments of that copy cover it
--]]

function Withheld.withhold(view: View)
	local withheld: Withheld? = view.withheld
	if not withheld then
		return
	end

	local records: number, looks: number = 0, 0
	local bands: number = Store.tune.bands
	local aims: { number } = Store.tune.aims
	local run: number = Store.run
	local elapsed: number = Store.elapsed
	local relayRate: number = Store.relayRate

	for _, slot: number in view.tracked do
		local flags: number = buffer.readu16(view.flags, slot * 2)
		local mark: number = buffer.readu8(withheld.flags, slot)

		-- Only a body in this run's states that isn't Parked can be held back
		if
			buffer.readu32(Unparked, slot * 4) ~= run
			or not bit32.btest(flags, CULLED)
			or bit32.btest(flags, SENT)
			or buffer.readu8(Kinds, slot) ~= PLAYER
		then
			if mark ~= 0 then
				buffer.writeu8(withheld.flags, slot, 0)
			end

			continue
		end

		local generation: number = buffer.readu8(Generations, slot)
		local aim: number

		if not bit32.btest(mark, WITHHELD) or buffer.readu8(withheld.lives, slot) ~= generation then
			-- It joins the withheld set, so its record goes now, with both parts of its look
			mark = WITHHELD + WITHHELD_HELD
			if dressed(slot) then
				mark += WITHHELD_LOOK
			end

			buffer.writeu8(withheld.lives, slot, generation)
			buffer.writeu16(withheld.lookSent, slot * 2, buffer.readu16(LookVersions, slot * 2))
			buffer.writeu16(withheld.heldSent, slot * 2, buffer.readu16(HeldVersions, slot * 2))
			aim = 1
		else
			if moved(withheld.lookSent, LookVersions, slot) and dressed(slot) then
				mark = bit32.bor(bit32.band(mark, bit32.bnot(WITHHELD_LOOK_CARRIED)), WITHHELD_LOOK)
			end

			if moved(withheld.heldSent, HeldVersions, slot) then
				mark = bit32.bor(bit32.band(mark, bit32.bnot(WITHHELD_HELD_CARRIED)), WITHHELD_HELD)
			end

			local rate: number = aims[bands - bit32.extract(flags, EDGES_AT, EDGES_WIDTH)]
			aim = buffer.readf32(withheld.aim, slot * 4) + math.min(rate * elapsed / relayRate, 1)
		end

		if aim >= 1 then
			aim -= 1
			records += 1
			WithheldRecords[records] = slot
		end

		buffer.writef32(withheld.aim, slot * 4, aim)
		buffer.writeu8(withheld.flags, slot, mark)

		if bit32.btest(mark, WITHHELD_LOOK + WITHHELD_HELD) then
			looks += 1
			WithheldLooks[looks] = slot
		end
	end

	if records + looks == 0 then
		return
	end

	-- A look entry rides beside a copy, whose acknowledgment clears it, so a run that has sent the target nothing
	-- sends it an empty block, inside its hard room
	if looks > 0 and not Store.copied and fits(view, 0, 0, Store.hard) then
		flush()
	end

	local logged: boolean = Store.copied
	local sequence: number = view.newest

	for index: number = 1, looks do
		local slot: number = WithheldLooks[index]
		local mark: number = buffer.readu8(withheld.flags, slot)
		local look: boolean = bit32.btest(mark, WITHHELD_LOOK)
		local held: boolean = bit32.btest(mark, WITHHELD_HELD)

		keep(entryBytes(slot, look, held), WithheldOut.lookCount, sequence)
		fillLook(WithheldOut, slot, look, held)

		if logged then
			if look then
				mark = carry(view, slot, WITHHELD_LOOK_PART, mark, WITHHELD_LOOK_CARRIED, withheld.lookFrom)
			end

			if held then
				mark = carry(view, slot, WITHHELD_HELD_PART, mark, WITHHELD_HELD_CARRIED, withheld.heldFrom)
			end

			buffer.writeu8(withheld.flags, slot, mark)
		end
	end

	for index: number = 1, records do
		keep(RECORD_BYTES, 0, sequence)

		local count: number = WithheldOut.recordCount + 1
		WithheldOut.records[count] = WithheldRecords[index] * RECORD_BYTES
		WithheldOut.recordCount = count
	end

	sendWithheld()
end

return Withheld
