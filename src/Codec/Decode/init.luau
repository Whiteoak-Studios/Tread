--[[
    The pure decoder behind Tread.decode, for clips and tools: each layout
    read for its CODEC_VERSION into new tables, with every block of the
    game's fields handed back as its packed bytes
--]]

--!strict
local Command = require(script.Parent.Command)
local Constants = require(script.Parent.Parent.Constants)
local Feed = require(script.Parent.Feed)
local Keyframe = require(script.Parent.Keyframe)
local Parts = require(script.Parts)
local Record = require(script.Parent.Record)
local State = require(script.Parent.Parent.Step.State)
local Tap = require(script.Parent.Tap)

local SHARES: Command.Limits = Parts.SHARES
local CHECK_AT: number = Constants.COMMAND_BYTES + Constants.PREFIX_BYTES -- A command's check, after its fields' length
local WIRE_COMMAND_BYTES: number = CHECK_AT + Constants.CHECK_BYTES -- Before its game fields

type Decoded = Parts.Decoded
type Reader = (data: buffer) -> Decoded

local Decode = {}

--[[
    A relay block, held to a relay block's bound
--]]

local function readRelay(data: buffer): Decoded
	return Parts.readBlock(data, Constants.MAX_RELAY_BYTES)
end

--[[
    A withheld block, refused when it carries anything but looks and whole
    records
--]]

local function readWithheld(data: buffer): Decoded
	local block: Decoded = Parts.readBlock(data, Constants.MAX_RELAY_BYTES)
	if #block.reveals > 0 or #block.hides > 0 or #block.footsteps > 0 then
		error("A withheld block carries looks and records, and no reveals, hides or footstep entries")
	elseif #block.changes > 0 then
		error("A withheld block carries whole records only, and no change records")
	end

	return block
end

--[[
    A feed: its OwnerState decoded, and each look it stepped
--]]

local function readFeed(data: buffer): Decoded
	local feed: Feed.Feed = Feed.new()
	Feed.read(data, feed, SHARES)

	local looks: { Decoded } = {}
	for index: number = 1, feed.count do
		local look: Feed.Look = feed.looks[index]
		looks[index] = { yaw = look.yaw, pitch = look.pitch, headYaw = look.headYaw, headPitch = look.headPitch }
	end

	return {
		owner = Parts.readOwner(data, feed.ownerAt, feed.ownerLength),
		looks = looks,
	}
end

--[[
    A keyframe: each character with its record decoded, each platform's id
    and tick, the gravity and the view's own character
--]]

local function readKeyframe(data: buffer): Decoded
	local keyframe: Keyframe.Keyframe = Keyframe.read(data)

	local characters: { Decoded } = {}
	for index: number, character: Keyframe.Character in keyframe.characters do
		characters[index] = {
			kind = character.kind,
			withheld = character.withheld,
			record = Parts.readRecord(character.record, 0),
			look = character.look,
			held = character.held,
		}
	end

	local platforms: { Decoded } = {}
	for index: number, platform: Keyframe.Platform in keyframe.platforms do
		platforms[index] = { id = platform.id, tick = platform.tick }
	end

	-- The view's own character, which no relay block lists, nil when it has none
	local own: Decoded? = nil
	local kept: Keyframe.Own? = keyframe.own
	if kept then
		local slot: number, generation: number = Record.split(kept.id)
		own = { id = kept.id, slot = slot, generation = generation, look = kept.look, held = kept.held }
	end

	return {
		version = Constants.CODEC_VERSION,
		hash = keyframe.hash,
		tick = keyframe.tick,
		sequence = keyframe.sequence,
		characters = characters,
		platforms = platforms,
		gravity = keyframe.gravity,
		own = own,
	}
end

--[[
    A record on its own, refused unless data is exactly one record's bytes
--]]

local function readOneRecord(data: buffer): Decoded
	if buffer.len(data) ~= Constants.RECORD_BYTES then
		error(`A record is {Constants.RECORD_BYTES} B, not {buffer.len(data)}`)
	end

	return Parts.readRecord(data, 0)
end

--[[
    An OwnerState that fills all of data
--]]

local function readOwnerState(data: buffer): Decoded
	return Parts.readOwner(data, 0, buffer.len(data))
end

--[[
    One command as Move carries it: Tread's 11 B, its game fields' u8
    length, its u32 check, then those fields
--]]

local function readCommand(data: buffer): Decoded
	local length: number = buffer.len(data)
	if length < WIRE_COMMAND_BYTES then
		error(`A command is at least {WIRE_COMMAND_BYTES} B, not {length}`)
	end

	local fieldsLength: number = buffer.readu8(data, Constants.COMMAND_BYTES)
	if fieldsLength > Constants.MAX_COMMAND_FIELDS or WIRE_COMMAND_BYTES + fieldsLength ~= length then
		error(`A command's {fieldsLength} B of game fields don't end its {length} B`)
	end

	local wire: Command.Wire = {
		moveX = buffer.readi8(data, 0),
		moveZ = buffer.readi8(data, 1),
		buttons = buffer.readu16(data, 2),
		yaw = buffer.readu16(data, 4),
		pitch = buffer.readi16(data, 6),
		lean = buffer.readi8(data, 8),
		headYaw = buffer.readi8(data, 9),
		headPitch = buffer.readi8(data, 10),
		fields = Parts.slice(data, WIRE_COMMAND_BYTES, fieldsLength),
		check = buffer.readu32(data, CHECK_AT),
	}

	local command: State.Command = Command.new()
	Command.read(wire, command, nil, SHARES)

	return {
		forward = command.forward,
		right = command.right,
		jump = command.jump,
		crouch = command.crouch,
		sprint = command.sprint,
		aim = command.aim,
		yaw = command.yaw,
		pitch = command.pitch,
		lean = command.lean,
		headYaw = command.headYaw,
		headPitch = command.headPitch,
		fields = wire.fields,
		check = wire.check,
	}
end

--[[
    A tap frame: each block decoded as a relay block, each record with its
    send reason beside its fields, and the OwnerState with the slot and
    generation of the character it is for, the view lag in milliseconds
    and the looks it stepped in the feed's shape, nil when it has none
--]]

local function readTap(data: buffer): Decoded
	local frame: Tap.Frame = Tap.read(data, SHARES)

	local blocks: { Decoded } = {}
	for index: number, part: Tap.Part in frame.blocks do
		local block: Decoded = Parts.readBlock(part.data, Constants.TAP_BLOCK_BYTES)
		for at: number, record: Decoded in block.records do
			record.reason = part.reasons[at]
		end

		blocks[index] = block
	end

	local owner: Decoded? = nil
	local kept: Tap.Owner? = frame.owner
	if kept then
		local decoded: Decoded = readOwnerState(kept.data)
		decoded.slot, decoded.generation = Record.split(kept.id)
		decoded.lag = kept.lag
		decoded.looks = kept.looks
		owner = decoded
	end

	return {
		tick = frame.tick,
		blocks = blocks,
		owner = owner,
	}
end

--[[
    A snapshot: every taken slot with its kind, rig, look and held item, the
    parts as their packed bytes
--]]

local function readSnapshot(data: buffer): Decoded
	local snapshot: Tap.Snapshot = Tap.readSnapshot(data)

	local slots: { Decoded } = {}
	for index: number, entry: Tap.Entry in snapshot.slots do
		slots[index] = {
			slot = entry.slot,
			generation = entry.generation,
			kind = entry.kind,
			rig = entry.rig,
			look = entry.look,
			held = entry.held,
		}
	end

	return {
		version = Constants.CODEC_VERSION,
		hash = snapshot.hash,
		slots = slots,
	}
end

-- Each CODEC_VERSION's readers by the layout's name, the live codec's for the current version
local Readers: { [number]: { [string]: Reader } } = {
	[Constants.CODEC_VERSION] = {
		relay = readRelay,
		withheld = readWithheld,
		owner = readOwnerState,
		feed = readFeed,
		keyframe = readKeyframe,
		record = readOneRecord,
		command = readCommand,
		tap = readTap,
		snapshot = readSnapshot,
	},
}

--[[
    Decodes data as the layout kind names, relay, withheld, owner, feed,
    keyframe, record, command, tap or snapshot, as CODEC_VERSION version
    packed it. It may allocate, since nothing calls it on a hot path, and it
    errors on a version or kind it has no reader for and on bytes that
    aren't that layout
--]]

function Decode.decode(version: number, kind: string, data: buffer): { [string]: any }
	local readers: { [string]: Reader }? = Readers[version]
	if not readers then
		error(`Tread decodes CODEC_VERSION {Constants.CODEC_VERSION}, not {version}`)
	end

	local reader: Reader? = readers[kind]
	if not reader then
		local kinds: string = "relay, withheld, owner, feed, keyframe, record, command, tap and snapshot"
		error(`Tread decodes {kinds}, not {kind}`)
	elseif type(data) ~= "buffer" then
		error(`Tread decodes a buffer, not a {type(data)}`)
	end

	return reader(data)
end

return Decode
