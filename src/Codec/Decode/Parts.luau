--[[
    The parts several of Decode's layouts carry, each read into new tables:
    a record with its state word unpacked, an OwnerState, a change record
    and a relay block
--]]

--!strict
local Block = require(script.Parent.Parent.Block)
local Change = require(script.Parent.Parent.Change)
local Command = require(script.Parent.Parent.Command)
local Constants = require(script.Parent.Parent.Parent.Constants)
local OwnerState = require(script.Parent.Parent.OwnerState)
local Record = require(script.Parent.Parent.Record)
local State = require(script.Parent.Parent.Parent.Step.State)
local StateWord = require(script.Parent.Parent.StateWord)

-- Lean and the head offset come back as shares of the game's limits, from -1 to 1, since a decoder isn't given them
local SHARES: Command.Limits = { lean = 1, headCone = 1 }

-- A change record's fields in the record's units, as Record reads them
local YAW_SCALE: number = Constants.YAW_SCALE
local PITCH_SCALE: number = Constants.RECORD_PITCH_SCALE
local BASE_AT: number = Constants.CHANGE_BASE_AT -- A change's base and mask, after its slot and generation
local MASK_AT: number = Constants.CHANGE_MASK_AT

export type Decoded = { [string]: any }

local Parts = {
	SHARES = SHARES, -- The limits every one of Decode's readers hands a codec
}

--[[
    A copy of length bytes of data from at
--]]

local function slice(data: buffer, at: number, length: number): buffer
	local part: buffer = buffer.create(length)
	buffer.copy(part, 0, data, at, length)

	return part
end

Parts.slice = slice

--[[
    A packed state word's fields, unpacked into a new table
--]]

local function word(packed: number): StateWord.Word
	local unpacked: StateWord.Word = {
		mode = "Ground",
		posture = "Stand",
		sprint = false,
		aim = false,
		waterLevel = "Dry",
		jumps = 0,
		lands = 0,
		heavy = false,
		epoch = 0,
	}
	StateWord.unpack(packed, unpacked)

	return unpacked
end

--[[
    The record at offset of data, its state word's fields beside its own
--]]

local function readRecord(data: buffer, offset: number): Decoded
	local record: Record.Record = Record.new()
	Record.read(data, offset, record, SHARES)

	local unpacked: StateWord.Word = word(record.word)

	return {
		slot = record.slot,
		generation = record.generation,
		position = record.position,
		platform = record.platform,
		yaw = record.yaw,
		pitch = record.pitch,
		lean = record.lean,
		headYaw = record.headYaw,
		headPitch = record.headPitch,
		mode = unpacked.mode,
		posture = unpacked.posture,
		sprint = unpacked.sprint,
		aim = unpacked.aim,
		waterLevel = unpacked.waterLevel,
		jumps = unpacked.jumps,
		lands = unpacked.lands,
		heavy = unpacked.heavy,
		epoch = unpacked.epoch, -- The parity a record carries
	}
end

Parts.readRecord = readRecord

--[[
    The OwnerState of length bytes at offset of data, Tread's fields by name
    and the game's two blocks as their packed bytes
--]]

function Parts.readOwner(data: buffer, offset: number, length: number): Decoded
	local state: State.State = State.new()
	OwnerState.read(data, offset, length, state, nil, SHARES)

	-- The game's two blocks behind their lengths, which OwnerState.read has checked end its bytes
	local serverAt: number = offset + Constants.OWNER_STATE_BYTES + Constants.PREFIX_BYTES
	local serverLength: number = buffer.readu8(data, serverAt - Constants.PREFIX_BYTES)
	local rulesAt: number = serverAt + serverLength + Constants.PREFIX_BYTES
	local rulesLength: number = buffer.readu8(data, rulesAt - Constants.PREFIX_BYTES)

	return {
		command = state.command,
		tick = state.tick,
		depth = state.depth,
		position = state.position,
		velocity = state.velocity,
		facing = state.facing,
		mode = state.mode,
		posture = state.posture,
		sprint = state.sprint,
		aim = state.aim,
		waterLevel = state.waterLevel,
		jumps = state.jumps,
		lands = state.lands,
		heavy = state.heavy,
		epoch = state.epoch,
		platform = state.platform,
		moveMode = state.moveMode,
		grounded = state.grounded,
		lean = state.lean,
		eyeHeight = state.eyeHeight,
		apex = state.apex,
		groundHeight = state.groundHeight,
		groundTicks = state.groundTicks,
		airTicks = state.airTicks,
		mantleTicks = state.mantleTicks,
		slideCooldown = state.slideCooldown,
		mantleRise = state.mantleRise,
		ladder = state.ladder,
		fields = slice(data, serverAt, serverLength), -- The server-set block
		block = slice(data, rulesAt, rulesLength), -- The rule-state block
	}
end

--[[
    A change record's fields as it carries them, with no baseline to rebuild
    its record from: X, Z and a Y step as differences in studs, a whole Y in
    studs, yaw and pitch in radians, the state word unpacked and the last
    byte as it is, since its meaning rides in the baseline's Z
--]]

local function readChange(data: buffer, at: number): Decoded
	local slot: number, generation: number = Record.split(buffer.readu16(data, at))
	local mask: number = buffer.readu8(data, at + MASK_AT)
	local offset: number = at + Constants.CHANGE_HEADER_BYTES
	local change: Decoded = {
		slot = slot,
		generation = generation,
		base = buffer.readu8(data, at + BASE_AT),
		mask = mask,
	}

	if bit32.btest(mask, Change.X) then
		change.dx = buffer.readi16(data, offset) * Constants.RECORD_QUANTUM
		offset += 2
	end

	if bit32.btest(mask, Change.Z) then
		change.dz = buffer.readi16(data, offset) * Constants.RECORD_QUANTUM
		offset += 2
	end

	if bit32.btest(mask, Change.Y_STEP) then
		change.dy = buffer.readi8(data, offset) * Constants.RECORD_HEIGHT_QUANTUM
		offset += 1
	elseif bit32.btest(mask, Change.Y) then
		change.y = buffer.readu16(data, offset) * Constants.RECORD_HEIGHT_QUANTUM + Constants.HEIGHT_MIN
		offset += 2
	end

	if bit32.btest(mask, Change.YAW) then
		change.yaw = buffer.readu16(data, offset) / YAW_SCALE
		offset += 2
	end

	if bit32.btest(mask, Change.PITCH) then
		change.pitch = buffer.readi8(data, offset) / PITCH_SCALE
		offset += 1
	end

	if bit32.btest(mask, Change.WORD) then
		change.word = word(buffer.readu16(data, offset))
		offset += 2
	end

	if bit32.btest(mask, Change.LAST) then
		change.last = buffer.readu8(data, offset)
	end

	return change
end

--[[
    A block of at most bound bytes: each reveal with its past, the hides,
    the looks, the footsteps, the whole records and the change records, the
    look and held parts as their packed bytes
--]]

function Parts.readBlock(data: buffer, bound: number): Decoded
	local block: Block.Block = Block.new()
	Block.read(data, block, bound)

	-- Each reveal with its past, oldest first, each record's age in relay ticks before the block's beside it
	local reveals: { Decoded } = {}
	for index: number = 1, block.revealCount do
		local reveal: Block.Reveal = block.reveals[index]
		local past: { Decoded } = {}
		local at: number = reveal.pastAt or 0

		for entry: number = 1, reveal.pastCount or 0 do
			past[entry] = { age = buffer.readu8(data, at), record = readRecord(data, at + 1) }
			at += Constants.PAST_BYTES
		end

		reveals[index] = { slot = reveal.slot, generation = reveal.generation, kind = reveal.kind, past = past }
	end

	local hides: { Decoded } = {}
	for index: number = 1, block.hideCount do
		local hide: Block.Hide = block.hides[index]
		hides[index] = { slot = hide.slot, generation = hide.generation, culled = hide.culled }
	end

	local looks: { Decoded } = {}
	for index: number = 1, block.lookCount do
		local look: Block.Look = block.looks[index]
		local entry: Decoded = { slot = look.slot, generation = look.generation }

		if look.look then
			entry.look = slice(data, look.lookAt, look.lookLength)
		end

		if look.held then
			entry.held = slice(data, look.heldAt, look.heldLength)
		end

		looks[index] = entry
	end

	local footsteps: { Decoded } = {}
	for index: number = 1, block.footstepCount do
		local step: Block.Footstep = { at = vector.zero, kind = "Walk", material = Enum.Material.Air }
		Block.readFootstep(data, block.footsteps[index], step)
		footsteps[index] = { at = step.at, kind = step.kind, material = step.material }
	end

	local records: { Decoded } = {}
	for index: number = 1, block.recordCount do
		records[index] = readRecord(data, block.records[index])
	end

	local changes: { Decoded } = {}
	for index: number = 1, block.changeCount do
		changes[index] = readChange(data, block.changeOffsets[index])
	end

	return {
		sequence = block.sequence,
		tick = block.tick,
		reveals = reveals,
		hides = hides,
		looks = looks,
		footsteps = footsteps,
		records = records,
		changes = changes,
	}
end

return Parts
