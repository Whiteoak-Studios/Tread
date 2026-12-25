--[[
    The run's walk of the live states: each body's record and held item
    encoded once for every viewer, its footsteps timed, and its facts filed
    in the world where every turn reads them
--]]

--!strict
--!native
local Command = require(script.Parent.Parent.Parent.Codec.Command)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Fields = require(script.Parent.Parent.Parent.Codec.Fields)
local Footsteps = require(script.Parent.Footsteps)
local Pool = require(script.Parent.Parent.RelayWorkers.Pool)
local Record = require(script.Parent.Parent.Parent.Codec.Record)
local Sequence = require(script.Parent.Parent.Parent.Codec.Sequence)
local Slots = require(script.Parent.Parent.Slots)
local State = require(script.Parent.Parent.Parent.Step.State)
local StateWord = require(script.Parent.Parent.Parent.Codec.StateWord)
local Store = require(script.Parent.Store)
local Taps = require(script.Parent.Parent.Taps)
local Turn = require(script.Parent.Turn)
local Types = require(script.Parent.Parent.Config.Types.Relay)
local Wire = require(script.Parent.Wire)

local SLOTS: number = Constants.SLOTS
local RECORD_BYTES: number = Constants.RECORD_BYTES
local MAX_HELD: number = Constants.MAX_HELD
local DEPTH: number = Constants.CHANGE_DEPTH -- Relay runs of records the history keeps, a plane a run
local WRAP: number = Constants.U16_VALUES -- The values a u16 wire number wraps through
local TURN: number = 360 -- Degrees
local QUARTER_TURN: number = TURN / 4 -- The degrees a record's pitch steps reach either way

local TURN_CHANGE: number = 0.5 -- Degrees a yaw or pitch moves by before the move alone counts as a change
local YAW_CHANGE: number = Constants.ANGLE_STEPS * TURN_CHANGE / TURN -- That move in a record's yaw steps
local PITCH_CHANGE: number = Constants.RECORD_PITCH_STEPS * TURN_CHANGE / QUARTER_TURN -- And in its pitch steps

-- The code the world keeps for each kind, its place in Block's list from 0
local KIND_CODES: { [string]: number } = Turn.KIND_CODES
local PLAYER: number = KIND_CODES.Player
local NPC: number = KIND_CODES.Npc

type Command = State.Command
type Layout = Fields.Layout
type Limits = Command.Limits
type Platforms = Types.Platforms
type Pool = Pool.Pool
type State = State.State
type Values = State.Values
type World = Turn.World

-- The world every turn reads, which the front fills each run from the states
local World: World = Turn.world
local Present: buffer = World.present
local Since: buffer = World.since
local Generations: buffer = World.generations
local Kinds: buffer = World.kinds
local Unparked: buffer = World.unparked
local Facings: buffer = World.facings
local Positions: { vector } = World.positions
local Walk: buffer = World.walk
local Records: buffer = World.records
local Changed: buffer = World.changed
local Helds: buffer = World.helds
local HeldLengths: buffer = World.heldLengths
local HeldVersions: buffer = World.heldVersions
local Header: Wire.Shared = Store.header

local References: buffer = buffer.create(SLOTS * RECORD_BYTES) -- The record each change is measured from
local Scratch: Record.Record = Record.new()
local HeldScratch: buffer = buffer.create(MAX_HELD)

local walk: typeof(Footsteps.walk) = Footsteps.walk

local Encode = {}

-- Whether the record just encoded at an offset of Records changed from its reference, a turn under the threshold
-- left out
local function changed(at: number): boolean
	if
		buffer.readu16(Records, at) ~= buffer.readu16(References, at)
		or buffer.readu32(Records, at + 2) ~= buffer.readu32(References, at + 2)
		or buffer.readu32(Records, at + 6) ~= buffer.readu32(References, at + 6)
		or buffer.readu16(Records, at + 13) ~= buffer.readu16(References, at + 13)
		or buffer.readu8(Records, at + 15) ~= buffer.readu8(References, at + 15)
	then
		return true
	end

	local yaw: number = Sequence.difference(buffer.readu16(Records, at + 10), buffer.readu16(References, at + 10))
	local pitch: number = buffer.readi8(Records, at + 12) - buffer.readi8(References, at + 12)

	return math.abs(yaw) >= YAW_CHANGE or math.abs(pitch) >= PITCH_CHANGE
end

--[[
    Encodes a slot's record once for every viewer: its place, its facing
    and its state word from the state, and its pitch and head offset from
    the command it last stepped, which the step has already held to the cone.
    A rider's place is in its platform's space while platforms holds where
    that platform stands this tick, and in world coordinates otherwise. While
    records go as changes, the history's plane for the run keeps it too
--]]

local function encode(
	slot: number,
	state: State,
	command: Command?,
	generation: number,
	platforms: Platforms?,
	run: number,
	runTick: number,
	limits: Limits,
	changes: boolean
)
	local record: Record.Record = Scratch
	record.slot = slot
	record.generation = generation
	record.position = state.position
	record.platform = 0
	record.yaw = state.facing
	record.word = StateWord.pack(state)
	record.lean = state.lean

	local platform: number = state.platform
	if platforms and platform ~= 0 then
		local at: vector? = platforms[platform]
		if at then
			record.platform = platform
			record.position = state.position - at
		end
	end

	if command then
		record.pitch = command.pitch
		record.headYaw = command.headYaw
		record.headPitch = command.headPitch
	else
		record.pitch = 0
		record.headYaw = 0
		record.headPitch = 0
	end

	local at: number = slot * RECORD_BYTES
	Record.write(record, Records, at, limits)

	if changes then
		buffer.copy(World.history, ((run % DEPTH) * SLOTS + slot) * RECORD_BYTES, Records, at, RECORD_BYTES)
	end

	if changed(at) then
		buffer.copy(References, at, Records, at, RECORD_BYTES)
		buffer.writeu32(Changed, slot * 4, runTick)
	end
end

-- Whether length bytes of packed match those of kept from at
local function same(packed: buffer, kept: buffer, at: number, length: number): boolean
	for index: number = 0, length - 1 do
		if buffer.readu8(packed, index) ~= buffer.readu8(kept, at + index) then
			return false
		end
	end

	return true
end

-- A copy of length bytes of source from at, in a buffer of its own
local function slice(source: buffer, at: number, length: number): buffer
	local part: buffer = buffer.create(length)
	buffer.copy(part, 0, source, at, length)

	return part
end

--[[
    Packs a slot's held item from its state and moves its version on when
    the bytes differ from the last run's, marking it for the workers' next
    hand-in. An empty table holds nothing, which travels as a held part of
    length 0
--]]

local function hold(slot: number, held: Values, layout: Layout, pool: Pool?)
	local length: number = 0
	if next(held) ~= nil then
		length = Fields.write(layout.held, held, HeldScratch, 0)
	end

	local at: number = slot * MAX_HELD
	local kept: number = buffer.readu8(HeldLengths, slot)
	if length == kept and same(HeldScratch, Helds, at, length) then
		return
	end

	-- The change is handed to the taps while the held item before it is still there
	if Taps.reliable then
		Taps.held(slot, slice(Helds, at, kept), slice(HeldScratch, 0, length))
	end

	buffer.copy(Helds, at, HeldScratch, 0, length)
	buffer.writeu8(HeldLengths, slot, length)
	buffer.writeu16(HeldVersions, slot * 2, (buffer.readu16(HeldVersions, slot * 2) + 1) % WRAP)

	if pool then
		Header.heldCount += 1
		Header.helds[Header.heldCount] = slot
	end
end

--[[
    Encodes each live body's record and footsteps once, a rider's in its
    platform's space where platforms holds that platform's place at the
    tick, and files the body by where it stands: each body's facts where
    every turn reads them, numbered in the order the states are walked,
    which each turn keeps. Gives how many it filed. One in the states with
    no entry is still marked unless Parked, as a withheld block asks only that
--]]

function Encode.bodies(states: { [number]: State }, commands: { [number]: Command }, platforms: Platforms?): number
	local run: number = Store.run
	local runTick: number = Store.runTick
	local limits: Limits = Store.limits
	local changes: boolean = Store.changes
	local layout: Layout = Store.layout
	local pool: Pool? = Store.workers
	local strideWalk: number = Store.strideWalk
	local strideSprint: number = Store.strideSprint
	local order: number = 0

	for slot: number, state: State in states do
		local generation: number, entry: Slots.Entry? = Slots.get(slot)
		if state.moveMode ~= "Parked" then
			buffer.writeu32(Unparked, slot * 4, run)
		end

		if not entry then
			continue
		end

		local kind: number = KIND_CODES[entry.kind]

		-- A streak of runs with the same life and kind starts at a run that follows one it wasn't handed in at
		if
			buffer.readu32(Present, slot * 4) ~= run - 1
			or buffer.readu8(Generations, slot) ~= generation
			or buffer.readu8(Kinds, slot) ~= kind
		then
			buffer.writeu32(Since, slot * 4, run)
		end

		buffer.writeu32(Present, slot * 4, run)
		buffer.writeu8(Generations, slot, generation)
		buffer.writeu8(Kinds, slot, kind)

		encode(slot, state, commands[slot], generation, platforms, run, runTick, limits, changes)
		hold(slot, state.held, layout, pool)

		if kind == PLAYER or kind == NPC then
			walk(slot, state, generation, run, strideWalk, strideSprint)
		end

		Positions[slot + 1] = state.position
		buffer.writef64(Facings, slot * 8, state.facing)

		order += 1
		buffer.writeu16(Walk, order * 2, slot)
	end

	return order
end

return Encode
