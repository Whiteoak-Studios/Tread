--[[
    A worker's side of a run's hand-ins, each read back as the front wrote
    it: the shared one into its own world, and its own, the calls queued for
    its views and the viewers it is handed
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Parent.Constants)
local Turn = require(script.Parent.Parent.Turn)
local Types = require(script.Parent.Parent.Config.Types.Wire)

local SLOTS: number = Constants.SLOTS
local RECORD_BYTES: number = Constants.RECORD_BYTES
local MAX_LOOK: number = Constants.MAX_LOOK
local MAX_HELD: number = Constants.MAX_HELD
local FOOTSTEP_BYTES: number = Constants.FOOTSTEP_BYTES
local DEPTH: number = Constants.CHANGE_DEPTH -- The history's planes, one a run
local BITS: number = 8 -- A byte's, each one slot's or one walk place's mark in a row
local ROW_BYTES: number = SLOTS // BITS -- A viewer's row of anti-ESP's answers, a bit a slot, as AntiEsp.answers lays it
local ID_BYTES: number = 4 -- A key's id, a u32

-- The shared hand-in: its header, then the run's bands, the looks and Invisible marks changed between runs, every
-- present body in walk order, the held items this run's walk changed, its footsteps and the ids of the keys a sink
-- observes
local SHARED_BYTES: number = 35
local TUNING_BYTES: number = 20 -- bands u8, flags u8, crowd size u16, crowd rate f64, crowd floor f64
local BAND_BYTES: number = 16 -- aim f64, floor f64
local EDGE_BYTES: number = 16 -- enter squared f64, leave squared f64
local LOOK_BYTES: number = 7 -- slot u16, look life u8, version u16, Invisible u8, length u8, then the look
local BODY_BYTES: number = 54 -- slot u16, life u8, kind u8, flags u8, place 3 f32, facing f64, changed u32, record,
-- then anti-ESP's kind u8 and team f64
local HELD_BYTES: number = 5 -- slot u16, version u16, length u8, then the held item
local STEP_BYTES: number = 15 + FOOTSTEP_BYTES -- slot u16, kind u8, place 3 f32, then the entry
local UNPARKED: number = 2 ^ 0 -- A body's flag: in the states and not Parked

-- A worker's own hand-in: its calls in call order, then its viewers in the front's order, each with no target followed
-- by its two rows of anti-ESP's answers, visible then quiet
local OWN_BYTES: number = 7 -- calls u32, viewers u16, flags u8
local RESEND: number = 2 ^ 0 -- Its flag: the worker drops its shadows first, so each view it runs goes whole
local CALL_BYTES: number = 15 -- kind u8, id u32, slot u16, value f64
local HAND_BYTES: number = 58 -- id u32, flags u8, slot u16, target u32, place 3 f32, look 3 f32, acknowledged u16,
-- received u16, sequence u16, traffic f64, team f64, delay u8
local HAS_SLOT: number = 2 ^ 0
local HAS_TARGET: number = 2 ^ 1
local HAS_LOOK: number = 2 ^ 2
local BACK: number = 2 ^ 3
local ZOOMED: number = 2 ^ 4
local MISSED: number = 2 ^ 5

type Hand = Types.Hand
type Shared = Types.Shared
type Steps = Turn.Steps
type Tuning = Turn.Tuning
type World = Turn.World

local Unpack = {}

-- Cuts a list a reader refills back to its first count entries
local function trim(list: { number }, count: number)
	for index: number = #list, count + 1, -1 do
		list[index] = nil
	end
end

--[[
    Reads a shared hand-in's header and the run's bands into into, the
    bands' lists refilled in place, and the looks and Invisible marks it
    carries into the world, as setLook and setInvisible left the front's,
    giving where its bodies start
--]]

function Unpack.readLooks(data: buffer, world: World, into: Shared): number
	into.run = buffer.readu32(data, 0)
	into.tick = buffer.readf64(data, 4)
	into.elapsed = buffer.readf64(data, 12)
	into.wire = buffer.readu16(data, 20)
	into.places = buffer.readu16(data, 22)
	into.lookCount = buffer.readu16(data, 24)
	into.heldCount = buffer.readu16(data, 26)
	into.observing = buffer.readu8(data, 32) ~= 0
	into.observedCount = buffer.readu16(data, 33)

	local tune: Tuning = into.tune
	local bands: number = buffer.readu8(data, SHARED_BYTES)
	local edges: number = math.max(bands - 1, 0)
	tune.bands = bands
	tune.flags = buffer.readu8(data, SHARED_BYTES + 1)
	tune.crowdSize = buffer.readu16(data, SHARED_BYTES + 2)
	tune.crowdRate = buffer.readf64(data, SHARED_BYTES + 4)
	tune.crowdFloor = buffer.readf64(data, SHARED_BYTES + 12)

	local at: number = SHARED_BYTES + TUNING_BYTES
	for band: number = 1, bands do
		tune.aims[band] = buffer.readf64(data, at)
		tune.floors[band] = buffer.readf64(data, at + 8)
		at += BAND_BYTES
	end

	for edge: number = 1, edges do
		tune.enters[edge] = buffer.readf64(data, at)
		tune.leaves[edge] = buffer.readf64(data, at + 8)
		at += EDGE_BYTES
	end

	trim(tune.aims, bands)
	trim(tune.floors, bands)
	trim(tune.enters, edges)
	trim(tune.leaves, edges)

	local looks: buffer = world.looks
	local lookLengths: buffer = world.lookLengths
	local lookLives: buffer = world.lookLives
	local lookVersions: buffer = world.lookVersions
	local invisible: buffer = world.invisible
	local marked: { number } = into.looks

	for index: number = 1, into.lookCount do
		local slot: number = buffer.readu16(data, at)
		local length: number = buffer.readu8(data, at + 6)

		buffer.writeu8(lookLives, slot, buffer.readu8(data, at + 2))
		buffer.writeu16(lookVersions, slot * 2, buffer.readu16(data, at + 3))
		buffer.writeu8(invisible, slot, buffer.readu8(data, at + 5))
		buffer.writeu8(lookLengths, slot, length)
		buffer.copy(looks, slot * MAX_LOOK, data, at + LOOK_BYTES, length)
		marked[index] = slot
		at += LOOK_BYTES + length
	end

	return at
end

-- Makes room for count footsteps in a run's buffers, which the walk fills afresh every run
local function stepRoom(steps: Steps, count: number)
	if count <= steps.capacity then
		return
	end

	local capacity: number = math.max(count, steps.capacity * 2)
	steps.capacity = capacity
	steps.slots = buffer.create(capacity * 2)
	steps.kinds = buffer.create(capacity)
	steps.data = buffer.create(capacity * FOOTSTEP_BYTES)
end

--[[
    Reads the rest of a shared hand-in from at into the world, as the front's
    walk of the states filled its own: each present body's facts, its record
    in the run's plane of the history while records go as changes, and its
    place in the walk; the held items; the footsteps; and into into, anti-ESP's
    kind and team for each present body and the observed keys' ids
--]]

function Unpack.readBodies(data: buffer, at: number, world: World, into: Shared, changes: boolean)
	local run: number = into.run
	local plane: number = (run % DEPTH) * SLOTS
	local present: buffer = world.present
	local since: buffer = world.since
	local generations: buffer = world.generations
	local kinds: buffer = world.kinds
	local unparked: buffer = world.unparked
	local positions: { vector } = world.positions
	local facings: buffer = world.facings
	local changed: buffer = world.changed
	local records: buffer = world.records
	local history: buffer = world.history
	local walk: buffer = world.walk
	local antiKinds: buffer = into.kinds
	local antiTeams: buffer = into.teams

	for place: number = 1, into.places do
		local slot: number = buffer.readu16(data, at)
		local life: number = buffer.readu8(data, at + 2)
		local kind: number = buffer.readu8(data, at + 3)

		-- A streak starts as the front's walk starts one, and afresh after a run this worker was not handed
		if
			buffer.readu32(present, slot * 4) ~= run - 1
			or buffer.readu8(generations, slot) ~= life
			or buffer.readu8(kinds, slot) ~= kind
		then
			buffer.writeu32(since, slot * 4, run)
		end

		buffer.writeu32(present, slot * 4, run)
		buffer.writeu8(generations, slot, life)
		buffer.writeu8(kinds, slot, kind)
		if bit32.btest(buffer.readu8(data, at + 4), UNPARKED) then
			buffer.writeu32(unparked, slot * 4, run)
		end

		positions[slot + 1] =
			vector.create(buffer.readf32(data, at + 5), buffer.readf32(data, at + 9), buffer.readf32(data, at + 13))
		buffer.copy(facings, slot * 8, data, at + 17, 8)
		buffer.writeu32(changed, slot * 4, buffer.readu32(data, at + 25))
		buffer.copy(records, slot * RECORD_BYTES, data, at + 29, RECORD_BYTES)
		if changes then
			buffer.copy(history, (plane + slot) * RECORD_BYTES, data, at + 29, RECORD_BYTES)
		end

		buffer.writeu16(walk, place * 2, slot)
		buffer.writeu8(antiKinds, slot, buffer.readu8(data, at + 45))
		buffer.copy(antiTeams, slot * 8, data, at + 46, 8)
		at += BODY_BYTES
	end

	local helds: buffer = world.helds
	local heldLengths: buffer = world.heldLengths
	local heldVersions: buffer = world.heldVersions
	local marked: { number } = into.helds

	for index: number = 1, into.heldCount do
		local slot: number = buffer.readu16(data, at)
		local length: number = buffer.readu8(data, at + 4)

		buffer.writeu16(heldVersions, slot * 2, buffer.readu16(data, at + 2))
		buffer.writeu8(heldLengths, slot, length)
		buffer.copy(helds, slot * MAX_HELD, data, at + HELD_BYTES, length)
		marked[index] = slot
		at += HELD_BYTES + length
	end

	local steps: Steps = world.steps
	local stepCount: number = buffer.readu32(data, 28)
	stepRoom(steps, stepCount)
	steps.count = stepCount

	local stepSlots: buffer = steps.slots
	local stepKinds: buffer = steps.kinds
	local stepPlaces: { vector } = steps.places
	local stepData: buffer = steps.data

	for index: number = 0, stepCount - 1 do
		buffer.writeu16(stepSlots, index * 2, buffer.readu16(data, at))
		buffer.writeu8(stepKinds, index, buffer.readu8(data, at + 2))
		stepPlaces[index + 1] =
			vector.create(buffer.readf32(data, at + 3), buffer.readf32(data, at + 7), buffer.readf32(data, at + 11))
		buffer.copy(stepData, index * FOOTSTEP_BYTES, data, at + 15, FOOTSTEP_BYTES)
		at += STEP_BYTES
	end

	local observed: { number } = into.observed
	for index: number = 1, into.observedCount do
		observed[index] = buffer.readu32(data, at)
		at += ID_BYTES
	end
end

-- How many calls an own hand-in carries
function Unpack.callCount(data: buffer): number
	return buffer.readu32(data, 0)
end

-- Whether an own hand-in has its worker send every view it runs whole
function Unpack.resend(data: buffer): boolean
	return bit32.btest(buffer.readu8(data, 6), RESEND)
end

-- An own hand-in's call at index from 1: its kind, id, slot and value
function Unpack.readCall(data: buffer, index: number): (number, number, number, number)
	local at: number = OWN_BYTES + (index - 1) * CALL_BYTES

	return buffer.readu8(data, at),
		buffer.readu32(data, at + 1),
		buffer.readu16(data, at + 5),
		buffer.readf64(data, at + 7)
end

-- The hand at index of a list, made the first time the list holds that many
local function handAt(hands: { Hand }, index: number): Hand
	local kept: Hand? = hands[index]
	if kept then
		return kept
	end

	local made: Hand = {
		id = 0,
		slot = nil,
		target = nil,
		position = vector.zero,
		look = nil,
		acknowledged = 0,
		received = 0,
		sequence = 0,
		back = false,
		zoomed = false,
		missed = false,
		traffic = 0,
		team = 0,
		row = 0,
		delay = 0,
	}
	hands[index] = made

	return made
end

--[[
    Reads an own hand-in's viewers into hands, in order, each table made the
    first time the list holds that many and reused after, each visible row
    given as its offset in data, its quiet row behind it, and gives how many
--]]

function Unpack.readOwn(data: buffer, hands: { Hand }): number
	local count: number = buffer.readu16(data, 4)
	local at: number = OWN_BYTES + buffer.readu32(data, 0) * CALL_BYTES

	for index: number = 1, count do
		local hand: Hand = handAt(hands, index)
		local flags: number = buffer.readu8(data, at + 4)
		hand.id = buffer.readu32(data, at)

		if bit32.btest(flags, HAS_SLOT) then
			hand.slot = buffer.readu16(data, at + 5)
		else
			hand.slot = nil
		end

		local target: number? = nil
		if bit32.btest(flags, HAS_TARGET) then
			target = buffer.readu32(data, at + 7)
		end

		hand.target = target
		hand.position =
			vector.create(buffer.readf32(data, at + 11), buffer.readf32(data, at + 15), buffer.readf32(data, at + 19))

		if bit32.btest(flags, HAS_LOOK) then
			hand.look = vector.create(
				buffer.readf32(data, at + 23),
				buffer.readf32(data, at + 27),
				buffer.readf32(data, at + 31)
			)
		else
			hand.look = nil
		end

		hand.back = bit32.btest(flags, BACK)
		hand.zoomed = bit32.btest(flags, ZOOMED)
		hand.missed = bit32.btest(flags, MISSED)
		hand.acknowledged = buffer.readu16(data, at + 35)
		hand.received = buffer.readu16(data, at + 37)
		hand.sequence = buffer.readu16(data, at + 39)
		hand.traffic = buffer.readf64(data, at + 41)
		hand.team = buffer.readf64(data, at + 49)
		hand.delay = buffer.readu8(data, at + 57)
		at += HAND_BYTES

		hand.row = 0
		if target == nil then
			hand.row = at
			at += ROW_BYTES * 2
		end
	end

	return count
end

return Unpack
