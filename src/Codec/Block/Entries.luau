--[[
    The relay block's reveal-and-kind, hide and look entries: each section
    written from a block or read into one in a single loop, which the
    block's write and read call once a section
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Constants)
local Record = require(script.Parent.Parent.Record)
local Types = require(script.Parent.Parent.Config.Types.Block)

-- The bits of a look entry's flags byte, each saying a part is present
local LOOK_FLAG: number = 0
local HELD_FLAG: number = 1
local FLAG_BITS: number = 2

-- The bits of a hide entry's reason byte
local CULLED_REASON: number = 0 -- Anti-ESP made the hide
local REASON_BITS: number = 1

-- A reveal's kind byte: the kind code in its low 5 bits, and in its top 3 the count of past records behind the entry
local PAST_AT: number = 5
local PAST_BITS: number = 3

type Block = Types.Block
type Hide = Types.Hide
type Kind = Types.Kind
type Look = Types.Look
type Reveal = Types.Reveal

local Entries = {}

--[[
    Writes the block's reveal-and-kind entries into data from offset, each
    player's past straight behind its entry, and gives the offset after
    them. A kind's code is its place in kinds, from 0
--]]

function Entries.writeReveals(block: Block, data: buffer, offset: number, revealCount: number, kinds: { Kind }): number
	for index: number = 1, revealCount do
		local reveal: Reveal = block.reveals[index]
		local kind: number? = table.find(kinds, reveal.kind)
		if not kind then
			error(`A reveal's kind is Player, Npc, Body or Sleeper, not {reveal.kind}`)
		end

		local count: number = reveal.pastCount or 0
		buffer.writeu16(data, offset, Record.id(reveal.slot, reveal.generation))
		buffer.writeu8(data, offset + 2, bit32.replace(kind - 1, count, PAST_AT, PAST_BITS))
		offset += Constants.REVEAL_BYTES

		if count > 0 then
			local pastData: buffer? = block.pastData
			local pastAt: number? = reveal.pastAt
			if not (pastData and pastAt) then
				error("A reveal's past records sit at its pastAt in the block's pastData, and it names no such place")
			end

			buffer.copy(data, offset, pastData, pastAt, count * Constants.PAST_BYTES)
			offset += count * Constants.PAST_BYTES
		end
	end

	return offset
end

--[[
    Writes the block's hide entries into data from offset, each with its
    reason byte, and gives the offset after them
--]]

function Entries.writeHides(block: Block, data: buffer, offset: number, hideCount: number): number
	for index: number = 1, hideCount do
		local hide: Hide = block.hides[index]
		local reason: number = 0

		if hide.culled then
			reason = bit32.replace(reason, 1, CULLED_REASON)
		end

		buffer.writeu16(data, offset, Record.id(hide.slot, hide.generation))
		buffer.writeu8(data, offset + 2, reason)
		offset += Constants.HIDE_BYTES
	end

	return offset
end

--[[
    Writes a look entry's part at offset as its u8 length and then its
    bytes from source, and gives the offset after it
--]]

local function writePart(data: buffer, offset: number, source: buffer, at: number, length: number): number
	buffer.writeu8(data, offset, length)
	buffer.copy(data, offset + Constants.PREFIX_BYTES, source, at, length)

	return offset + Constants.PREFIX_BYTES + length
end

--[[
    Writes the block's look entries into data from offset, each present
    part behind its flags, and gives the offset after them
--]]

function Entries.writeLooks(block: Block, data: buffer, offset: number, lookCount: number): number
	for index: number = 1, lookCount do
		local look: Look = block.looks[index]
		local flags: number = 0

		if look.look then
			flags = bit32.replace(flags, 1, LOOK_FLAG)
		end

		if look.held then
			flags = bit32.replace(flags, 1, HELD_FLAG)
		end

		buffer.writeu16(data, offset, Record.id(look.slot, look.generation))
		buffer.writeu8(data, offset + 2, flags)
		offset += Constants.LOOK_ENTRY_BYTES

		if look.look then
			offset = writePart(data, offset, look.lookData, look.lookAt, look.lookLength)
		end

		if look.held then
			offset = writePart(data, offset, look.heldData, look.heldAt, look.heldLength)
		end
	end

	return offset
end

--[[
    Errors when bytes more from offset pass a block's length
--]]

local function within(offset: number, bytes: number, length: number)
	if offset + bytes > length then
		error(`A relay block of {length} B ends inside the entry at byte {offset}`)
	end
end

--[[
    Reads a block's reveal-and-kind entries from offset into into, reusing
    its tables and checking each past where it lies in data, and gives the
    offset after them. A kind's code is its place in kinds, from 0
--]]

function Entries.readReveals(
	data: buffer,
	into: Block,
	offset: number,
	revealCount: number,
	length: number,
	kinds: { Kind }
): number
	for index: number = 1, revealCount do
		within(offset, Constants.REVEAL_BYTES, length)

		local reveal: Reveal = into.reveals[index]
		if not reveal then
			local made: Reveal = { slot = 0, generation = 0, kind = "Player" }
			into.reveals[index] = made
			reveal = made
		end

		local code: number = buffer.readu8(data, offset + 2)
		local kind: Kind? = kinds[bit32.extract(code, 0, PAST_AT) + 1]
		local count: number = bit32.extract(code, PAST_AT, PAST_BITS)
		if not kind then
			error(`A reveal's kind code {bit32.extract(code, 0, PAST_AT)} has no kind`)
		elseif count > 0 and kind ~= "Player" then
			error(`Only a Player's reveal carries past records, and this {kind}'s carries {count}`)
		end

		local id: number = buffer.readu16(data, offset)
		reveal.slot, reveal.generation = Record.split(id)
		reveal.kind = kind
		offset += Constants.REVEAL_BYTES

		if count > 0 then
			within(offset, count * Constants.PAST_BYTES, length)

			reveal.pastCount = count
			reveal.pastAt = offset

			-- Oldest first, so each age falls below the one before it, the first below the ticks a client keeps
			local before: number = Constants.CHANGE_DEPTH
			for _ = 1, count do
				local age: number = buffer.readu8(data, offset)
				if age < 1 or age >= Constants.CHANGE_DEPTH then
					error(`A reveal's past record is 1 to {Constants.CHANGE_DEPTH - 1} relay ticks old, not {age}`)
				elseif age >= before then
					error(`A reveal's past records go oldest first, and one {age} ticks old follows one {before} old`)
				elseif buffer.readu16(data, offset + 1) ~= id then
					error(`A reveal's past record names character {buffer.readu16(data, offset + 1)}, not its own {id}`)
				end

				before = age
				offset += Constants.PAST_BYTES
			end
		else
			reveal.pastCount = nil
			reveal.pastAt = nil
		end
	end

	return offset
end

--[[
    Reads a block's hide entries from offset into into, reusing its tables,
    and gives the offset after them
--]]

function Entries.readHides(data: buffer, into: Block, offset: number, hideCount: number, length: number): number
	for index: number = 1, hideCount do
		within(offset, Constants.HIDE_BYTES, length)

		local hide: Hide = into.hides[index]
		if not hide then
			hide = { slot = 0, generation = 0, culled = false }
			into.hides[index] = hide
		end

		local reason: number = buffer.readu8(data, offset + 2)
		if bit32.extract(reason, 0, REASON_BITS) ~= reason then
			error(`A hide entry's reason {reason} sets a bit no reason is given`)
		end

		hide.slot, hide.generation = Record.split(buffer.readu16(data, offset))
		hide.culled = bit32.extract(reason, CULLED_REASON) == 1
		offset += Constants.HIDE_BYTES
	end

	return offset
end

--[[
    Reads the length in front of a look entry's part at offset, and gives
    where its bytes start and how many there are
--]]

local function readPart(data: buffer, offset: number, length: number, bound: number): (number, number)
	within(offset, Constants.PREFIX_BYTES, length)

	local bytes: number = buffer.readu8(data, offset)
	if bytes > bound then
		error(`A look entry's part of {bytes} B passes its {bound} B`)
	end

	within(offset + Constants.PREFIX_BYTES, bytes, length)

	return offset + Constants.PREFIX_BYTES, bytes
end

--[[
    Reads a block's look entries from offset into into, reusing its tables
    and leaving each part in data where it lies, and gives the offset after
    them
--]]

function Entries.readLooks(data: buffer, into: Block, offset: number, lookCount: number, length: number): number
	for index: number = 1, lookCount do
		within(offset, Constants.LOOK_ENTRY_BYTES, length)

		local look: Look = into.looks[index]
		if not look then
			look = {
				slot = 0,
				generation = 0,
				look = false,
				lookData = data,
				lookAt = 0,
				lookLength = 0,
				held = false,
				heldData = data,
				heldAt = 0,
				heldLength = 0,
			}
			into.looks[index] = look
		end

		local flags: number = buffer.readu8(data, offset + 2)
		if bit32.extract(flags, 0, FLAG_BITS) ~= flags then
			error(`A look entry's flags {flags} set a bit no part is given`)
		end

		look.slot, look.generation = Record.split(buffer.readu16(data, offset))
		look.look = bit32.extract(flags, LOOK_FLAG) == 1
		look.held = bit32.extract(flags, HELD_FLAG) == 1
		look.lookData = data
		look.heldData = data
		look.lookLength = 0
		look.heldLength = 0
		offset += Constants.LOOK_ENTRY_BYTES

		if look.look then
			look.lookAt, look.lookLength = readPart(data, offset, length, Constants.MAX_LOOK)
			offset = look.lookAt + look.lookLength
		end

		if look.held then
			look.heldAt, look.heldLength = readPart(data, offset, length, Constants.MAX_HELD)
			offset = look.heldAt + look.heldLength
		end
	end

	return offset
end

return Entries
