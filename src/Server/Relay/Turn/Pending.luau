--[[
    What a viewer holds pending for each slot: the stretch a pair moves
    through as it is sent, tracked and let go, and the acknowledgments that
    clear what each remembered block carried
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Parent.Constants)
local Retire = require(script.Parent.Retire)
local Sequence = require(script.Parent.Parent.Parent.Parent.Codec.Sequence)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.Turn)

local WRAP: number = Constants.U16_VALUES -- The values a u16 wire number wraps through
local SEQUENCES: number = WRAP - Constants.FIRST_SEQUENCE -- A viewer's sequences run 1 to 65,535, so 0 still means none

-- What a viewer's acknowledgment can clear: the blocks it can still name and the pending entries and records they
-- carried, each logged as its slot times ENTRY_PARTS plus its part
local RING: number = 64
local LOG: number = 8192
local ENTRY_PARTS: number = 6
local VISIBILITY: number = 0 -- A reveal or a hide
local LOOK_PART: number = 1
local WITHHELD_LOOK_PART: number = 3 -- A withheld character's look, which rides the withheld block beside the copy
local WITHHELD_HELD_PART: number = 4
local RECORD_PART: number = 5 -- A record, logged while records go as changes, a baseline once acknowledged

-- What a viewer holds for a slot, a bit each
local PAST: number = 2 ^ 1 -- The pending reveal is of a player its last run held culled, so it carries its past
local SENT: number = 2 ^ 3 -- Currently sent: from the tick its reveal is first carried until its hide is
local REVEAL: number = 2 ^ 4 -- A reveal pending
local HIDE: number = 2 ^ 5 -- A hide pending
local VISIBILITY_CARRIED: number = 2 ^ 6 -- The pending reveal or hide has ridden a block since it last changed
local LOOK: number = 2 ^ 7 -- The look pending
local LOOK_CARRIED: number = 2 ^ 8
local HELD: number = 2 ^ 9 -- The held item pending
local HELD_CARRIED: number = 2 ^ 10
local OUTSIDE: number = 2 ^ 12 -- Held to the out-of-view rate on its last run, so it is owed a record once it isn't
local LOOKS: number = LOOK + LOOK_CARRIED + HELD + HELD_CARRIED

-- What a watched target's withheld block holds for a slot, a bit each
local WITHHELD_LOOK: number = 2 ^ 1 -- Its look pending for the watchers
local WITHHELD_LOOK_CARRIED: number = 2 ^ 2
local WITHHELD_HELD: number = 2 ^ 3 -- Its held item pending for them
local WITHHELD_HELD_CARRIED: number = 2 ^ 4

type View = Types.View
type Withheld = Types.Withheld
type World = Types.World

local World: World = Store.world
local Generations: buffer = World.generations
local Kinds: buffer = World.kinds
local LookVersions: buffer = World.lookVersions
local LookLives: buffer = World.lookLives
local HeldVersions: buffer = World.heldVersions

local Pending = {}

-- Whether a slot's look is set for its current life
local function dressed(slot: number): boolean
	return buffer.readu8(LookLives, slot) == buffer.readu8(Generations, slot) + 1
end

-- Both parts of a slot's look pending afresh for a viewer, the look only once one is set for the slot's life
local function lookAgain(view: View, slot: number, flags: number): number
	flags = bit32.bor(bit32.band(flags, bit32.bnot(LOOKS)), HELD)
	if dressed(slot) then
		flags = bit32.bor(flags, LOOK)
	end

	buffer.writeu16(view.lookSent, slot * 2, buffer.readu16(LookVersions, slot * 2))
	buffer.writeu16(view.heldSent, slot * 2, buffer.readu16(HeldVersions, slot * 2))

	return flags
end
Pending.lookAgain = lookAgain

-- Whether a part's version moved on since it was last given out, marking the latest given
local function moved(sent: buffer, versions: buffer, slot: number): boolean
	local version: number = buffer.readu16(versions, slot * 2)
	if version == buffer.readu16(sent, slot * 2) then
		return false
	end

	buffer.writeu16(sent, slot * 2, version)

	return true
end

-- Each part of a slot's look pending again, its latest, when it changed since the viewer was last given it
local function restyle(view: View, slot: number, flags: number): number
	if moved(view.lookSent, LookVersions, slot) and dressed(slot) then
		flags = bit32.bor(bit32.band(flags, bit32.bnot(LOOK_CARRIED)), LOOK)
	end

	if moved(view.heldSent, HeldVersions, slot) then
		flags = bit32.bor(bit32.band(flags, bit32.bnot(HELD_CARRIED)), HELD)
	end

	return flags
end
Pending.restyle = restyle

-- A fresh pending reveal of the slot's current kind, with both parts of its look in the same block
local function revealAgain(view: View, slot: number, flags: number): number
	buffer.writeu8(view.kinds, slot, buffer.readu8(Kinds, slot))

	-- Its record rides with the reveal, so nothing is owed for a stretch held to the out-of-view rate before it
	local revealed: number = bit32.bor(bit32.band(flags, bit32.bnot(HIDE + VISIBILITY_CARRIED + OUTSIDE)), REVEAL)

	return lookAgain(view, slot, revealed)
end
Pending.revealAgain = revealAgain

--[[
    Moves a pair's stretch toward what the viewer should be sent: a reveal
    when it starts, changes kind or follows a hide that left, a hide when
    it ends, and the look's changes while it lasts. A reveal or a hide that
    never rode a block is taken back instead
--]]

function Pending.settle(view: View, slot: number, flags: number, wanted: boolean, generation: number): number
	if wanted then
		buffer.writeu8(view.generations, slot, generation)

		if bit32.btest(flags, HIDE) then
			-- Only restore an actual debt. A hide that never left has no receipt to
			-- await, and restoring it could overwrite the latest restyle's flags.
			if not bit32.btest(flags, SENT) then
				Retire.before(view, slot, flags)
				return revealAgain(view, slot, flags)
			end

			-- The hide never left, so the viewer was sent the character all along
			flags = bit32.band(flags, bit32.bnot(HIDE))
		end

		if not bit32.btest(flags, SENT + REVEAL) or buffer.readu8(view.kinds, slot) ~= buffer.readu8(Kinds, slot) then
			return revealAgain(view, slot, flags)
		end

		return restyle(view, slot, flags)
	end

	-- A hide rides on until it is acknowledged. Until it first leaves, the look waits with it in case it is taken
	-- back, and once it has left, the next reveal carries the whole look
	if bit32.btest(flags, HIDE) then
		if bit32.btest(flags, SENT) then
			return flags
		end

		return bit32.band(flags, bit32.bnot(LOOKS))
	end

	if bit32.btest(flags, SENT) then
		if bit32.btest(flags, REVEAL) then
			Retire.before(view, slot, flags)
		end
		return bit32.bor(bit32.band(flags, bit32.bnot(REVEAL + VISIBILITY_CARRIED)), HIDE)
	end

	return bit32.band(flags, bit32.bnot(REVEAL + VISIBILITY_CARRIED + LOOKS))
end

-- Adds a slot to the ones a viewer holds anything for, starting its record timing afresh
function Pending.track(view: View, slot: number)
	if buffer.readu16(view.places, slot * 2) ~= 0 then
		return
	end

	local tracked: { number } = view.tracked
	table.insert(tracked, slot)

	buffer.writeu16(view.places, slot * 2, #tracked)
	buffer.writeu8(view.repeats, slot, 0)
	buffer.writeu32(view.lastRecord, slot * 4, 0)
	buffer.writef32(view.aim, slot * 4, 0)
	buffer.writef32(view.floor, slot * 4, 0)
end

-- Takes a slot a viewer holds nothing more for out of its list, by moving the list's last slot into its place
function Pending.untrack(view: View, slot: number)
	local tracked: { number } = view.tracked
	local place: number = buffer.readu16(view.places, slot * 2)
	local last: number = tracked[#tracked]

	tracked[place] = last
	buffer.writeu16(view.places, last * 2, place)
	tracked[#tracked] = nil

	buffer.writeu16(view.places, slot * 2, 0)
	buffer.writeu16(view.flags, slot * 2, 0)

	local withheld: Withheld? = view.withheld
	if withheld then
		buffer.writeu8(withheld.flags, slot, 0)
	end
end

--[[
    Clears one pending entry a block carried, once the viewer acknowledged
    it, unless the entry changed after that block, so a newer one waits
    for an acknowledgment of its own
--]]

local function clear(view: View, slot: number, part: number, sequence: number)
	if part == WITHHELD_LOOK_PART or part == WITHHELD_HELD_PART then
		local withheld: Withheld? = view.withheld
		if not withheld then
			return
		end

		local mark: number = buffer.readu8(withheld.flags, slot)
		if part == WITHHELD_LOOK_PART then
			if
				bit32.btest(mark, WITHHELD_LOOK_CARRIED)
				and Sequence.difference(sequence, buffer.readu16(withheld.lookFrom, slot * 2)) >= 0
			then
				mark = bit32.band(mark, bit32.bnot(WITHHELD_LOOK + WITHHELD_LOOK_CARRIED))
			end
		elseif
			bit32.btest(mark, WITHHELD_HELD_CARRIED)
			and Sequence.difference(sequence, buffer.readu16(withheld.heldFrom, slot * 2)) >= 0
		then
			mark = bit32.band(mark, bit32.bnot(WITHHELD_HELD + WITHHELD_HELD_CARRIED))
		end

		buffer.writeu8(withheld.flags, slot, mark)

		return
	end

	local flags: number = buffer.readu16(view.flags, slot * 2)

	if part == VISIBILITY then
		local from: number = buffer.readu16(view.visibilityFrom, slot * 2)
		if bit32.btest(flags, VISIBILITY_CARRIED) and Sequence.difference(sequence, from) >= 0 then
			flags = bit32.band(flags, bit32.bnot(REVEAL + HIDE + VISIBILITY_CARRIED + PAST))
		end
	elseif part == LOOK_PART then
		if
			bit32.btest(flags, LOOK_CARRIED)
			and Sequence.difference(sequence, buffer.readu16(view.lookFrom, slot * 2)) >= 0
		then
			flags = bit32.band(flags, bit32.bnot(LOOK + LOOK_CARRIED))
		end
	elseif
		bit32.btest(flags, HELD_CARRIED)
		and Sequence.difference(sequence, buffer.readu16(view.heldFrom, slot * 2)) >= 0
	then
		flags = bit32.band(flags, bit32.bnot(HELD + HELD_CARRIED))
	end

	buffer.writeu16(view.flags, slot * 2, flags)
end

--[[
    Clears what one remembered block carried, once every recipient it went
    to has acknowledged it, and makes each record it carried from the view's
    floor on its slot's baseline, when newer than the one before
--]]

local function discharge(view: View, ring: number)
	local sequence: number = buffer.readu32(view.ringSequences, ring * 4) - 1
	local run: number = buffer.readu32(view.ringRuns, ring * 4)
	buffer.writeu32(view.ringSequences, ring * 4, 0)

	-- Entries the log has since written over ride on until a later block's acknowledgment clears them
	local start: number = buffer.readf64(view.ringStarts, ring * 8)
	if view.logHead - start > LOG then
		return
	end

	local log: buffer = view.log
	local baseRuns: buffer = view.baseRuns
	local baseFloor: number = view.baseFloor

	for index: number = start, start + buffer.readu16(view.ringCounts, ring * 2) - 1 do
		local code: number = buffer.readu16(log, (index % LOG) * 2)
		local slot: number = code // ENTRY_PARTS
		local part: number = code - slot * ENTRY_PARTS

		if part ~= RECORD_PART then
			clear(view, slot, part, sequence)
		elseif run >= baseFloor and run > buffer.readu32(baseRuns, slot * 4) then
			buffer.writeu32(baseRuns, slot * 4, run)
		end
	end
end
Pending.discharge = discharge

-- One recipient's acknowledgment of a block, its bit in the block's mask, which counts once and only for a block
-- that went to it
local function receipt(view: View, sequence: number, bit: number)
	local ring: number = sequence % RING
	if buffer.readu32(view.ringSequences, ring * 4) ~= sequence + 1 then
		return
	end

	local owed: number = buffer.readu32(view.ringOwed, ring * 4)
	if not bit32.btest(owed, bit) then
		return
	end

	owed = bit32.band(owed, bit32.bnot(bit))
	buffer.writeu32(view.ringOwed, ring * 4, owed)

	if owed == 0 then
		discharge(view, ring)
	end
end

-- Takes in one recipient's acknowledgment: its newest sequence, 0 for none, and the mask of the 16 before it
function Pending.acknowledge(view: View, newest: number, mask: number, bit: number)
	if newest ~= 0 then
		receipt(view, newest, bit)
	end

	for back: number = 1, Constants.ACK_MASK_BITS do
		if bit32.btest(mask, 2 ^ (back - 1)) then
			receipt(view, (newest - back) % WRAP, bit)
		end
	end
end

-- Numbers a view's next block past latest, the newest block a watcher's client was sent elsewhere, so an
-- acknowledgment its client still makes of those can never name one of the view's own
function Pending.renumber(view: View, latest: number)
	if latest ~= 0 and Sequence.difference(view.sequence, latest) <= 0 then
		view.sequence = latest % SEQUENCES + Constants.FIRST_SEQUENCE
	end
end

return Pending
