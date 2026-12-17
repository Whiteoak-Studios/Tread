--[[
    The relay block, server to viewer, at most 896 B: its header, its size
    against its bound, the footstep entries, records and change records it
    copies in, and the 10 B footstep entry a culled enemy's step rides in
--]]

--!strict
--!native
local Change = require(script.Parent.Change)
local Constants = require(script.Parent.Parent.Constants)
local Entries = require(script.Entries)
local Record = require(script.Parent.Record)
local Types = require(script.Parent.Config.Types.Block)

local U8_TOP: number = Constants.MAX_SECTION_ENTRIES -- The most entries a section's u8 count holds

-- A change record's base and mask, after its slot and generation
local BASE_AT: number = Constants.CHANGE_BASE_AT
local MASK_AT: number = Constants.CHANGE_MASK_AT

-- Each value's place in its list, from 0, is its code
local KINDS: { Kind } = { "Player", "Npc", "Body", "Sleeper" }
local STEPS: { Step } = { "Walk", "Sprint", "Jump", "Land" }

-- The types callers name through the block, which its types file holds
export type Kind = Types.Kind
export type Step = Types.Step
export type Reveal = Types.Reveal
export type Hide = Types.Hide
export type Look = Types.Look
export type Footstep = Types.Footstep
export type Block = Types.Block

-- Each material by its Enum value, which a footstep entry carries
local Materials: { [number]: Enum.Material } = {}
for _, material: Enum.Material in Enum.Material:GetEnumItems() do
	Materials[material.Value] = material
end

local Block = {
	KINDS = KINDS, -- The kinds by code, which a reveal and a keyframe's character carry
}

--[[
    An empty block, which a writer fills and a reader reads into, each
    reusing it
--]]

function Block.new(): Block
	local empty: buffer = buffer.create(0)

	return {
		sequence = 0,
		tick = 0,
		revealCount = 0,
		reveals = {} :: { Reveal },
		pastData = empty,
		hideCount = 0,
		hides = {} :: { Hide },
		lookCount = 0,
		looks = {} :: { Look },
		footstepCount = 0,
		footsteps = {} :: { number },
		footstepData = empty,
		recordCount = 0,
		records = {} :: { number },
		recordData = empty,
		changeCount = 0,
		changeData = empty,
		changeOffsets = {} :: { number },
		changeLengths = {} :: { number },
	}
end

--[[
    The bytes a look entry fills, erroring on a part past the bound its
    declarations keep to
--]]

local function lookBytes(look: Look): number
	local bytes: number = Constants.LOOK_ENTRY_BYTES

	if look.look then
		if not (look.lookLength >= 0 and look.lookLength <= Constants.MAX_LOOK) then
			error(`A look entry's look is 0 to {Constants.MAX_LOOK} B, not {look.lookLength}`)
		end

		bytes += Constants.PREFIX_BYTES + look.lookLength
	end

	if look.held then
		if not (look.heldLength >= 0 and look.heldLength <= Constants.MAX_HELD) then
			error(`A look entry's held item is 0 to {Constants.MAX_HELD} B, not {look.heldLength}`)
		end

		bytes += Constants.PREFIX_BYTES + look.heldLength
	end

	return bytes
end

--[[
    The bytes a reveal's past fills behind its entry, erroring on more than
    its kind byte counts or on any but a player's
--]]

local function pastBytes(reveal: Reveal): number
	local count: number = reveal.pastCount or 0
	if not (count >= 0 and count <= Constants.PAST_RECORDS) then
		error(`A reveal carries 0 to {Constants.PAST_RECORDS} past records, not {count}`)
	elseif count > 0 and reveal.kind ~= "Player" then
		error(`Only a Player's reveal carries past records, not this {reveal.kind}'s`)
	end

	return count * Constants.PAST_BYTES
end

--[[
    Writes a block into data from its first byte and gives the bytes it
    filled, its sections in order whatever order they were filled in, and
    each reveal's past straight behind its entry. It errors on a block past
    bound, 896 B unless a tap block's is given, or past data, on a section
    past the 255 its count holds, on a reveal with more than 7 past records
    or a past on any but a player's, and on a change record whose length
    isn't the one its mask names
--]]

function Block.write(block: Block, data: buffer, bound: number?): number
	local revealCount: number = block.revealCount
	local hideCount: number = block.hideCount
	local lookCount: number = block.lookCount
	local footstepCount: number = block.footstepCount
	local recordCount: number = block.recordCount
	local changeCount: number = block.changeCount or 0
	local most: number = bound or Constants.MAX_RELAY_BYTES

	local bytes: number = Constants.RELAY_HEADER_BYTES
		+ revealCount * Constants.REVEAL_BYTES
		+ hideCount * Constants.HIDE_BYTES
		+ footstepCount * Constants.FOOTSTEP_BYTES
		+ recordCount * Constants.RECORD_BYTES

	for index: number = 1, revealCount do
		bytes += pastBytes(block.reveals[index])
	end

	for index: number = 1, lookCount do
		bytes += lookBytes(block.looks[index])
	end

	for index: number = 1, changeCount do
		local length: number = block.changeLengths[index]
		local mask: number = buffer.readu8(block.changeData, block.changeOffsets[index] + MASK_AT)
		if Change.length(mask) ~= length then
			error(`A change record of {length} B doesn't fill the {Change.length(mask)} B its mask {mask} names`)
		end

		bytes += length
	end

	if not (bytes <= most and bytes <= buffer.len(data)) then
		error(`A relay block of {bytes} B passes its {most} B or its {buffer.len(data)} B buffer`)
	elseif math.max(revealCount, hideCount, lookCount, footstepCount, recordCount) > U8_TOP then
		error(`A relay block's sections hold at most {U8_TOP} entries each`)
	end

	buffer.writeu16(data, 0, block.sequence)
	buffer.writeu16(data, 2, block.tick)
	buffer.writeu8(data, 4, revealCount)
	buffer.writeu8(data, 5, hideCount)
	buffer.writeu8(data, 6, lookCount)
	buffer.writeu8(data, 7, footstepCount)
	buffer.writeu8(data, 8, recordCount)

	local offset: number = Constants.RELAY_HEADER_BYTES
	offset = Entries.writeReveals(block, data, offset, revealCount, KINDS)
	offset = Entries.writeHides(block, data, offset, hideCount)
	offset = Entries.writeLooks(block, data, offset, lookCount)

	for index: number = 1, footstepCount do
		buffer.copy(data, offset, block.footstepData, block.footsteps[index], Constants.FOOTSTEP_BYTES)
		offset += Constants.FOOTSTEP_BYTES
	end

	for index: number = 1, recordCount do
		buffer.copy(data, offset, block.recordData, block.records[index], Constants.RECORD_BYTES)
		offset += Constants.RECORD_BYTES
	end

	for index: number = 1, changeCount do
		local length: number = block.changeLengths[index]

		buffer.copy(data, offset, block.changeData, block.changeOffsets[index], length)
		offset += length
	end

	return offset
end

--[[
    Errors when bytes more from offset pass a block's length. Entries keeps
    the same check for its own loops, since each entry and change record
    runs it and a call into another file is one Luau won't inline
--]]

local function within(offset: number, bytes: number, length: number)
	if offset + bytes > length then
		error(`A relay block of {length} B ends inside the entry at byte {offset}`)
	end
end

--[[
    Reads a block into into, reusing its entry tables. Records, a reveal's
    past records, change records, footstep entries and look parts are left
    in data, at the offsets into names, so a reader decodes each where it
    lies, a change against the client's store. It errors on a block that
    isn't one: past bound, 896 B unless a tap block's is given, a section
    past its end, a kind, flag or reason no value is given, a past on any
    reveal but a player's, a past record whose age isn't 1 to 31 relay
    ticks and below the one before it or whose character isn't the
    reveal's, or a change record whose base is outside 1 to 31 or whose
    mask holds Y both ways
--]]

function Block.read(data: buffer, into: Block, bound: number?)
	local length: number = buffer.len(data)
	local most: number = bound or Constants.MAX_RELAY_BYTES
	if not (length >= Constants.RELAY_HEADER_BYTES and length <= most) then
		error(`A relay block is {Constants.RELAY_HEADER_BYTES} to {most} B, not {length}`)
	end

	local revealCount: number = buffer.readu8(data, 4)
	local hideCount: number = buffer.readu8(data, 5)
	local lookCount: number = buffer.readu8(data, 6)
	local footstepCount: number = buffer.readu8(data, 7)
	local recordCount: number = buffer.readu8(data, 8)
	local offset: number = Constants.RELAY_HEADER_BYTES

	into.sequence = buffer.readu16(data, 0)
	into.tick = buffer.readu16(data, 2)

	offset = Entries.readReveals(data, into, offset, revealCount, length, KINDS)
	offset = Entries.readHides(data, into, offset, hideCount, length)
	offset = Entries.readLooks(data, into, offset, lookCount, length)

	within(offset, footstepCount * Constants.FOOTSTEP_BYTES, length)

	for index: number = 1, footstepCount do
		into.footsteps[index] = offset
		offset += Constants.FOOTSTEP_BYTES
	end

	within(offset, recordCount * Constants.RECORD_BYTES, length)

	for index: number = 1, recordCount do
		into.records[index] = offset
		offset += Constants.RECORD_BYTES
	end

	-- Change records fill the rest, each as long as its mask names
	local changeCount: number = 0
	while offset < length do
		within(offset, Constants.CHANGE_HEADER_BYTES, length)

		local base: number = buffer.readu8(data, offset + BASE_AT)
		local mask: number = buffer.readu8(data, offset + MASK_AT)
		local bytes: number = Change.length(mask)

		if base < 1 or base >= Constants.CHANGE_DEPTH then
			error(`A change record's base is 1 to {Constants.CHANGE_DEPTH - 1} relay ticks back, not {base}`)
		elseif bytes == 0 then
			error(`A change record's mask {mask} holds Y both as a step and whole`)
		end

		within(offset, bytes, length)

		changeCount += 1
		into.changeOffsets[changeCount] = offset
		into.changeLengths[changeCount] = bytes
		offset += bytes
	end

	into.revealCount = revealCount
	into.pastData = data
	into.hideCount = hideCount
	into.lookCount = lookCount
	into.footstepCount = footstepCount
	into.footstepData = data
	into.recordCount = recordCount
	into.recordData = data
	into.changeCount = changeCount
	into.changeData = data
end

--[[
    Encodes a footstep entry into the 10 B of data from offset: X and Z
    at the record's precision with the kind in X's top 4 bits, Y, and the
    ground material
--]]

function Block.writeFootstep(step: Footstep, data: buffer, offset: number)
	local kind: number? = table.find(STEPS, step.kind)
	if not kind then
		error(`A footstep's kind is Walk, Sprint, Jump or Land, not {step.kind}`)
	end

	local zTop: number = 0 -- A footstep's Z keeps its top 4 bits clear
	Record.writePosition(step.at, kind - 1, zTop, data, offset)
	buffer.writeu16(data, offset + 8, step.material.Value)
end

--[[
    Decodes the footstep entry at offset of data into into, erroring on a
    kind or material no value is given
--]]

function Block.readFootstep(data: buffer, offset: number, into: Footstep)
	local at: vector, xTop: number, zTop: number = Record.readPosition(data, offset)
	local kind: Step? = STEPS[xTop + 1]
	local material: Enum.Material? = Materials[buffer.readu16(data, offset + 8)]

	if not (kind and material and zTop == 0) then
		error(`The footstep entry at byte {offset} names a kind or material no value is given`)
	end

	into.at = at
	into.kind = kind
	into.material = material
end

return Block
