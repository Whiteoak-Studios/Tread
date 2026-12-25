--[[
    The front's side of a run's hand-ins: the shared one every worker reads,
    and each worker's own, with the calls queued for its views between runs
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Parent.Constants)
local Delivery = require(script.Parent.Parent.Turn.Delivery)
local Turn = require(script.Parent.Parent.Turn)
local Types = require(script.Parent.Parent.Config.Types.Wire)

local SLOTS: number = Constants.SLOTS
local RECORD_BYTES: number = Constants.RECORD_BYTES
local MAX_LOOK: number = Constants.MAX_LOOK
local MAX_HELD: number = Constants.MAX_HELD
local FOOTSTEP_BYTES: number = Constants.FOOTSTEP_BYTES
local BITS: number = 8 -- A byte's, each one slot's or one walk place's mark in a row
local ROW_BYTES: number = SLOTS // BITS -- A viewer's row of anti-ESP's answers, a bit a slot, as AntiEsp.answers lays it
local U16_TOP: number = 2 ^ 16 - 1 -- The most a u16 count holds, and a u16 slot's mark for none
local ID_BYTES: number = 4 -- A key's id, a u32
local CALLS_START: number = 64 -- The calls a log holds before it doubles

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

type Calls = Types.Calls
type Hand = Types.Hand
type Shared = Types.Shared
type Steps = Turn.Steps
type Tuning = Turn.Tuning
type World = Turn.World

local HandIn = {}

-- Errors naming a count past the u16 its field holds
local function bounded(count: number, what: string)
	if count > U16_TOP then
		error(`A relay hand-in or result holds at most {U16_TOP} {what}, not {count}`)
	end
end

--[[
    The shared hand-in for a run, from the world the front's walk of the
    states filled and what shared gives: the run's bands, the looks and
    Invisible marks changed since the last run, every present body in walk
    order with anti-ESP's kind and team for it, the held items the walk
    changed, the footsteps and the keys a sink observes
--]]

function HandIn.writeShared(world: World, shared: Shared): buffer
	local places: number = shared.places
	local lookCount: number = shared.lookCount
	local heldCount: number = shared.heldCount
	local observedCount: number = shared.observedCount
	local steps: Steps = world.steps
	local stepCount: number = steps.count
	local lookLengths: buffer = world.lookLengths
	local heldLengths: buffer = world.heldLengths
	local tune: Tuning = shared.tune
	local bands: number = tune.bands
	local edges: number = math.max(bands - 1, 0)

	bounded(math.max(places, lookCount, heldCount, observedCount), "places, marks or observed keys")

	local size: number = SHARED_BYTES + places * BODY_BYTES + stepCount * STEP_BYTES + observedCount * ID_BYTES
	size += TUNING_BYTES + bands * BAND_BYTES + edges * EDGE_BYTES
	for index: number = 1, lookCount do
		size += LOOK_BYTES + buffer.readu8(lookLengths, shared.looks[index])
	end

	for index: number = 1, heldCount do
		size += HELD_BYTES + buffer.readu8(heldLengths, shared.helds[index])
	end

	local data: buffer = buffer.create(size)
	local run: number = shared.run
	buffer.writeu32(data, 0, run)
	buffer.writef64(data, 4, shared.tick)
	buffer.writef64(data, 12, shared.elapsed)
	buffer.writeu16(data, 20, shared.wire)
	buffer.writeu16(data, 22, places)
	buffer.writeu16(data, 24, lookCount)
	buffer.writeu16(data, 26, heldCount)
	buffer.writeu32(data, 28, stepCount)
	buffer.writeu8(data, 32, shared.observing and 1 or 0)
	buffer.writeu16(data, 33, observedCount)

	buffer.writeu8(data, SHARED_BYTES, bands)
	buffer.writeu8(data, SHARED_BYTES + 1, tune.flags)
	buffer.writeu16(data, SHARED_BYTES + 2, tune.crowdSize)
	buffer.writef64(data, SHARED_BYTES + 4, tune.crowdRate)
	buffer.writef64(data, SHARED_BYTES + 12, tune.crowdFloor)

	local at: number = SHARED_BYTES + TUNING_BYTES
	for band: number = 1, bands do
		buffer.writef64(data, at, tune.aims[band])
		buffer.writef64(data, at + 8, tune.floors[band])
		at += BAND_BYTES
	end

	for edge: number = 1, edges do
		buffer.writef64(data, at, tune.enters[edge])
		buffer.writef64(data, at + 8, tune.leaves[edge])
		at += EDGE_BYTES
	end

	local looks: buffer = world.looks
	local lookLives: buffer = world.lookLives
	local lookVersions: buffer = world.lookVersions
	local invisible: buffer = world.invisible

	for index: number = 1, lookCount do
		local slot: number = shared.looks[index]
		local length: number = buffer.readu8(lookLengths, slot)

		buffer.writeu16(data, at, slot)
		buffer.writeu8(data, at + 2, buffer.readu8(lookLives, slot))
		buffer.writeu16(data, at + 3, buffer.readu16(lookVersions, slot * 2))
		buffer.writeu8(data, at + 5, buffer.readu8(invisible, slot))
		buffer.writeu8(data, at + 6, length)
		buffer.copy(data, at + LOOK_BYTES, looks, slot * MAX_LOOK, length)
		at += LOOK_BYTES + length
	end

	local walk: buffer = world.walk
	local generations: buffer = world.generations
	local kinds: buffer = world.kinds
	local unparked: buffer = world.unparked
	local positions: { vector } = world.positions
	local facings: buffer = world.facings
	local changed: buffer = world.changed
	local records: buffer = world.records
	local antiKinds: buffer = shared.kinds
	local antiTeams: buffer = shared.teams

	for place: number = 1, places do
		local slot: number = buffer.readu16(walk, place * 2)
		local position: vector = positions[slot + 1]
		local flags: number = 0
		if buffer.readu32(unparked, slot * 4) == run then
			flags = UNPARKED
		end

		buffer.writeu16(data, at, slot)
		buffer.writeu8(data, at + 2, buffer.readu8(generations, slot))
		buffer.writeu8(data, at + 3, buffer.readu8(kinds, slot))
		buffer.writeu8(data, at + 4, flags)
		buffer.writef32(data, at + 5, position.x)
		buffer.writef32(data, at + 9, position.y)
		buffer.writef32(data, at + 13, position.z)
		buffer.copy(data, at + 17, facings, slot * 8, 8)
		buffer.writeu32(data, at + 25, buffer.readu32(changed, slot * 4))
		buffer.copy(data, at + 29, records, slot * RECORD_BYTES, RECORD_BYTES)
		buffer.writeu8(data, at + 45, buffer.readu8(antiKinds, slot))
		buffer.copy(data, at + 46, antiTeams, slot * 8, 8)
		at += BODY_BYTES
	end

	local helds: buffer = world.helds
	local heldVersions: buffer = world.heldVersions

	for index: number = 1, heldCount do
		local slot: number = shared.helds[index]
		local length: number = buffer.readu8(heldLengths, slot)

		buffer.writeu16(data, at, slot)
		buffer.writeu16(data, at + 2, buffer.readu16(heldVersions, slot * 2))
		buffer.writeu8(data, at + 4, length)
		buffer.copy(data, at + HELD_BYTES, helds, slot * MAX_HELD, length)
		at += HELD_BYTES + length
	end

	local stepSlots: buffer = steps.slots
	local stepKinds: buffer = steps.kinds
	local stepPlaces: { vector } = steps.places
	local stepData: buffer = steps.data

	for index: number = 0, stepCount - 1 do
		local place: vector = stepPlaces[index + 1]

		buffer.writeu16(data, at, buffer.readu16(stepSlots, index * 2))
		buffer.writeu8(data, at + 2, buffer.readu8(stepKinds, index))
		buffer.writef32(data, at + 3, place.x)
		buffer.writef32(data, at + 7, place.y)
		buffer.writef32(data, at + 11, place.z)
		buffer.copy(data, at + 15, stepData, index * FOOTSTEP_BYTES, FOOTSTEP_BYTES)
		at += STEP_BYTES
	end

	for index: number = 1, observedCount do
		buffer.writeu32(data, at, shared.observed[index])
		at += ID_BYTES
	end

	return data
end

--[[
    An empty log of the calls queued for one worker's views
--]]

function HandIn.calls(): Calls
	return { data = buffer.create(CALLS_START * CALL_BYTES), count = 0 }
end

--[[
    Queues one call for a worker's view, keyed by its id: SHOT_NEAR with
    its shooter's slot and the relay tick its raised rate lasts through,
    REVEAL with its slot, REVEAL_ALL with the run its floor starts at,
    SET_DISTANCE with the distance, REMOVE with neither, and REJECT
    with the abandoned run and no viewer. Pass 0 where none
--]]

function HandIn.call(calls: Calls, kind: number, id: number, slot: number, value: number)
	local at: number = calls.count * CALL_BYTES
	local data: buffer = calls.data

	if at + CALL_BYTES > buffer.len(data) then
		local grown: buffer = buffer.create(buffer.len(data) * 2)
		buffer.copy(grown, 0, data, 0, at)
		calls.data = grown
		data = grown
	end

	buffer.writeu8(data, at, kind)
	buffer.writeu32(data, at + 1, id)
	buffer.writeu16(data, at + 5, slot)
	buffer.writef64(data, at + 7, value)
	calls.count += 1
end

--[[
    A worker's own hand-in: the calls queued for its views, then its first
    count hands in the front's order, each with no target followed by its
    rows of anti-ESP's answers, copied from visible and quiet at the hand's
    row. With resend, the worker sends every view it runs whole
--]]

function HandIn.writeOwn(
	calls: Calls,
	hands: { Hand },
	count: number,
	visible: buffer,
	quiet: buffer,
	resend: boolean
): buffer
	bounded(count, "viewers")

	local callBytes: number = calls.count * CALL_BYTES
	local size: number = OWN_BYTES + callBytes + count * HAND_BYTES
	for index: number = 1, count do
		if hands[index].target == nil then
			size += ROW_BYTES * 2
		end
	end

	local data: buffer = buffer.create(size)
	buffer.writeu32(data, 0, calls.count)
	buffer.writeu16(data, 4, count)
	buffer.writeu8(data, Delivery.FLAGS_AT, (resend and RESEND or 0) + (Delivery.on and Delivery.FLAG or 0))
	buffer.copy(data, OWN_BYTES, calls.data, 0, callBytes)

	local at: number = OWN_BYTES + callBytes
	for index: number = 1, count do
		local hand: Hand = hands[index]
		local slot: number? = hand.slot
		local target: number? = hand.target
		local look: vector? = hand.look
		local position: vector = hand.position
		local flags: number = 0

		buffer.writeu32(data, at, hand.id)
		if slot ~= nil then
			flags += HAS_SLOT
			buffer.writeu16(data, at + 5, slot)
		end

		if target ~= nil then
			flags += HAS_TARGET
			buffer.writeu32(data, at + 7, target)
		end

		buffer.writef32(data, at + 11, position.x)
		buffer.writef32(data, at + 15, position.y)
		buffer.writef32(data, at + 19, position.z)
		if look ~= nil then
			flags += HAS_LOOK
			buffer.writef32(data, at + 23, look.x)
			buffer.writef32(data, at + 27, look.y)
			buffer.writef32(data, at + 31, look.z)
		end

		if hand.back then
			flags += BACK
		end

		if hand.zoomed then
			flags += ZOOMED
		end

		if hand.missed then
			flags += MISSED
		end

		buffer.writeu8(data, at + 4, flags)
		buffer.writeu16(data, at + 35, hand.acknowledged)
		buffer.writeu16(data, at + 37, hand.received)
		buffer.writeu16(data, at + 39, hand.sequence)
		buffer.writef64(data, at + 41, hand.traffic)
		buffer.writef64(data, at + 49, hand.team)
		buffer.writeu8(data, at + 57, hand.delay or 0)
		at += HAND_BYTES

		if target == nil then
			buffer.copy(data, at, visible, hand.row, ROW_BYTES)
			buffer.copy(data, at + ROW_BYTES, quiet, hand.row, ROW_BYTES)
			at += ROW_BYTES * 2
		end
	end

	return data
end

return HandIn
