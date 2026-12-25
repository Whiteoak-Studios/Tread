--[[
    The relay's shared hand-in round-trips through its writer and readers
    with every field at its edges, then one band into the same reader cuts
    its lists, and an empty one carries its header alone
--]]

--!strict
local WireSides = require("../../Fixtures/Relay/WireSides")

local SLOTS: number = 4096 -- Constants.SLOTS
local TOP_SLOT: number = SLOTS - 1
local RECORD_BYTES: number = 16
local MAX_LOOK: number = 64
local MAX_HELD: number = 16
local FOOTSTEP_BYTES: number = 10
local DEPTH: number = 32
local U16_TOP: number = 2 ^ 16 - 1
local U32_TOP: number = 2 ^ 32 - 1
local STEPS: number = 300 -- Past the 256 a world's footstep buffers start with
local SHARED_HEADER: number = 35 -- A shared hand-in's header
local TUNING_HEADER: number = 20 -- Its bands' count, flags and crowd fields, before each band and edge
local MAX_BANDS: number = 8 -- Constants.MAX_BANDS
local U8_TOP: number = 2 ^ 8 - 1

local emptyShared: (Shared: any) -> any = WireSides.emptyShared
local pattern: (length: number, seed: number) -> buffer = WireSides.pattern
local same: (a: buffer, at: number, b: buffer, bAt: number, length: number) -> boolean = WireSides.same
local start: (turn: any) -> () = WireSides.start

type Check = (boolean, string) -> ()
type Sides = WireSides.Sides

--[[
    The shared hand-in at its edges: the most bands with every one of their
    fields at its top, slots 0 and 4,095, a life of 255, the longest look
    and held item beside empty ones, the u32 run and changed tick at their
    tops, a NaN team and facing, and more footsteps than a world's buffers
    start with; then one band into the same reader, its lists cut to it, and
    an empty one, with zero footsteps
--]]

local function shared(s: Sides, check: Check)
	local Shared: any = s.Shared
	local SharedRead: any = s.SharedRead
	local from: any = s.Turn.world
	local into: any = s.Other.world
	start(s.Other)

	local run: number = U32_TOP
	local bodies: { { [string]: any } } = {
		{
			slot = TOP_SLOT,
			life = 255,
			kind = 3,
			unparked = true,
			at = vector.create(8192, -1024, -8192),
			facing = -math.pi,
			changed = U32_TOP,
			team = 0 / 0,
			anti = 3,
		},
		{
			slot = 0,
			life = 0,
			kind = 0,
			unparked = false,
			at = vector.zero,
			facing = 0 / 0,
			changed = 0,
			team = -1.5,
			anti = 0,
		},
		{
			slot = 7,
			life = 9,
			kind = 1,
			unparked = true,
			at = vector.create(1.5, 2.25, -3.125),
			facing = 1e300,
			changed = 12345,
			team = 2 ^ 53,
			anti = 1,
		},
	}

	local sharedOut: any = emptyShared(Shared)
	sharedOut.run = run
	sharedOut.tick = 2 ^ 40 + 0.5
	sharedOut.elapsed = 3
	sharedOut.wire = U16_TOP
	sharedOut.places = #bodies
	sharedOut.observing = true

	-- The most bands and edges, each f64 a value of its own, a NaN and an infinity among them
	local tune: any = sharedOut.tune
	tune.bands = MAX_BANDS
	tune.flags = U8_TOP
	tune.crowdSize = U16_TOP
	tune.crowdRate = 1e300
	tune.crowdFloor = 0.5
	for band: number = 1, MAX_BANDS do
		tune.aims[band] = band * 2.5
		tune.floors[band] = band * 1.25
	end

	for edge: number = 1, MAX_BANDS - 1 do
		tune.enters[edge] = (edge * 1000.5) ^ 2
		tune.leaves[edge] = (edge * 1100.25) ^ 2
	end

	tune.floors[MAX_BANDS] = 0 / 0
	tune.leaves[MAX_BANDS - 1] = math.huge

	for place: number, body: { [string]: any } in bodies do
		local slot: number = body.slot
		buffer.writeu16(from.walk, place * 2, slot)
		buffer.writeu8(from.generations, slot, body.life)
		buffer.writeu8(from.kinds, slot, body.kind)
		if body.unparked then
			buffer.writeu32(from.unparked, slot * 4, run)
		end

		from.positions[slot + 1] = body.at
		buffer.writef64(from.facings, slot * 8, body.facing)
		buffer.writeu32(from.changed, slot * 4, body.changed)
		buffer.copy(from.records, slot * RECORD_BYTES, pattern(RECORD_BYTES, slot))
		buffer.writeu8(sharedOut.kinds, slot, body.anti)
		buffer.writef64(sharedOut.teams, slot * 8, body.team)
	end

	-- The longest look and held item on the top slot, empty ones on slot 0
	buffer.copy(from.looks, TOP_SLOT * MAX_LOOK, pattern(MAX_LOOK, 1))
	buffer.writeu8(from.lookLengths, TOP_SLOT, MAX_LOOK)
	buffer.writeu8(from.lookLives, TOP_SLOT, 255)
	buffer.writeu16(from.lookVersions, TOP_SLOT * 2, U16_TOP)
	buffer.writeu8(from.invisible, TOP_SLOT, 255)
	buffer.copy(from.helds, TOP_SLOT * MAX_HELD, pattern(MAX_HELD, 2))
	buffer.writeu8(from.heldLengths, TOP_SLOT, MAX_HELD)
	buffer.writeu16(from.heldVersions, TOP_SLOT * 2, U16_TOP)
	buffer.writeu16(from.heldVersions, 0, 1)

	sharedOut.looks = { 0, TOP_SLOT }
	sharedOut.lookCount = 2
	sharedOut.helds = { TOP_SLOT, 0 }
	sharedOut.heldCount = 2
	sharedOut.observed = { 1, U32_TOP, 77 }
	sharedOut.observedCount = 3

	local steps: any = from.steps
	steps.capacity = STEPS
	steps.slots = buffer.create(STEPS * 2)
	steps.kinds = buffer.create(STEPS)
	steps.data = pattern(STEPS * FOOTSTEP_BYTES, 3)
	steps.count = STEPS
	for index: number = 0, STEPS - 1 do
		local slot: number = index % 2 == 0 and 0 or TOP_SLOT
		buffer.writeu16(steps.slots, index * 2, slot)
		buffer.writeu8(steps.kinds, index, index % 4 + 1)
		steps.places[index + 1] = vector.create(index, -index / 4, index * 2)
	end

	local data: buffer = Shared.writeShared(from, sharedOut)
	local read: any = emptyShared(Shared)
	local readTune: any = read.tune
	local readAims: { number } = readTune.aims
	local at: number = SharedRead.readLooks(data, into, read)
	SharedRead.readBodies(data, at, into, read, true)

	for _, field: string in
		{ "run", "tick", "elapsed", "wire", "places", "lookCount", "heldCount", "observing", "observedCount" }
	do
		check(
			read[field] == sharedOut[field],
			`The shared hand-in's {field} came back {read[field]}, not {sharedOut[field]}`
		)
	end

	--[[
	    Whether two f64s match, a NaN matching a NaN, so the NaN compares
	--]]

	local function sameNumber(a: number, b: number): boolean
		return a == b or (a ~= a and b ~= b)
	end

	check(read.tune == readTune and readTune.aims == readAims, "The reader's bands came back in new tables")
	for _, field: string in { "bands", "flags", "crowdSize", "crowdRate", "crowdFloor" } do
		check(readTune[field] == tune[field], `The bands' {field} came back {readTune[field]}, not {tune[field]}`)
	end

	for _, list: string in { "aims", "floors", "enters", "leaves" } do
		check(#readTune[list] == #tune[list], `The bands' {list} came back {#readTune[list]} long, not {#tune[list]}`)
		for index: number, value: number in tune[list] do
			check(sameNumber(readTune[list][index], value), `The bands' {list}[{index}] came back otherwise`)
		end
	end

	local plane: number = (run % DEPTH) * SLOTS
	for place: number, body: { [string]: any } in bodies do
		local slot: number = body.slot
		local unparked: boolean = buffer.readu32(into.unparked, slot * 4) == run
		check(buffer.readu16(into.walk, place * 2) == slot, `Walk place {place} came back other than slot {slot}`)
		check(buffer.readu32(into.present, slot * 4) == run, `Slot {slot} came back not present this run`)
		check(buffer.readu8(into.generations, slot) == body.life, `Slot {slot}'s life came back wrong`)
		check(buffer.readu8(into.kinds, slot) == body.kind, `Slot {slot}'s kind came back wrong`)
		check(unparked == body.unparked, `Slot {slot}'s unparked mark came back {unparked}`)
		check(into.positions[slot + 1] == body.at, `Slot {slot}'s place came back {into.positions[slot + 1]}`)
		check(same(into.facings, slot * 8, from.facings, slot * 8, 8), `Slot {slot}'s facing came back other bytes`)
		check(buffer.readu32(into.changed, slot * 4) == body.changed, `Slot {slot}'s changed tick came back wrong`)
		check(
			same(into.records, slot * RECORD_BYTES, from.records, slot * RECORD_BYTES, RECORD_BYTES),
			`Slot {slot}'s record came back other bytes`
		)
		check(
			same(into.history, (plane + slot) * RECORD_BYTES, from.records, slot * RECORD_BYTES, RECORD_BYTES),
			`Slot {slot}'s record missed the run's plane of the history`
		)
		check(buffer.readu8(read.kinds, slot) == body.anti, `Slot {slot}'s anti-ESP kind came back wrong`)
		check(same(read.teams, slot * 8, sharedOut.teams, slot * 8, 8), `Slot {slot}'s team came back other bytes`)
	end

	for _, slot: number in { 0, TOP_SLOT } do
		local length: number = buffer.readu8(from.lookLengths, slot)
		check(buffer.readu8(into.lookLengths, slot) == length, `Slot {slot}'s look length came back wrong`)
		check(
			same(into.looks, slot * MAX_LOOK, from.looks, slot * MAX_LOOK, length),
			`Slot {slot}'s look came back other bytes`
		)
		check(
			buffer.readu8(into.lookLives, slot) == buffer.readu8(from.lookLives, slot),
			`Slot {slot}'s look life came back wrong`
		)
		check(
			buffer.readu16(into.lookVersions, slot * 2) == buffer.readu16(from.lookVersions, slot * 2),
			`Slot {slot}'s look version came back wrong`
		)
		check(
			buffer.readu8(into.invisible, slot) == buffer.readu8(from.invisible, slot),
			`Slot {slot}'s Invisible mark came back wrong`
		)

		local held: number = buffer.readu8(from.heldLengths, slot)
		check(buffer.readu8(into.heldLengths, slot) == held, `Slot {slot}'s held length came back wrong`)
		check(
			same(into.helds, slot * MAX_HELD, from.helds, slot * MAX_HELD, held),
			`Slot {slot}'s held item came back other bytes`
		)
		check(
			buffer.readu16(into.heldVersions, slot * 2) == buffer.readu16(from.heldVersions, slot * 2),
			`Slot {slot}'s held version came back wrong`
		)
	end

	check(read.looks[1] == 0 and read.looks[2] == TOP_SLOT, "The looks' marks came back in another order")
	check(read.helds[1] == TOP_SLOT and read.helds[2] == 0, "The held items' marks came back in another order")
	check(
		read.observed[1] == 1 and read.observed[2] == U32_TOP and read.observed[3] == 77,
		"The observed ids came back wrong"
	)

	local intoSteps: any = into.steps
	check(
		intoSteps.count == STEPS and intoSteps.capacity >= STEPS,
		`{intoSteps.count} footsteps came back, not {STEPS}`
	)
	check(
		same(intoSteps.data, 0, steps.data, 0, STEPS * FOOTSTEP_BYTES),
		"The footsteps' entries came back other bytes"
	)
	for index: number = 0, STEPS - 1 do
		check(
			buffer.readu16(intoSteps.slots, index * 2) == buffer.readu16(steps.slots, index * 2),
			`Footstep {index}'s slot came back wrong`
		)
		check(
			buffer.readu8(intoSteps.kinds, index) == buffer.readu8(steps.kinds, index),
			`Footstep {index}'s kind came back wrong`
		)
		check(intoSteps.places[index + 1] == steps.places[index + 1], `Footstep {index}'s place came back wrong`)
	end

	-- One band into the same reader cuts its lists to it, with no edge
	local one: any = emptyShared(Shared)
	one.tune.bands = 1
	one.tune.aims[1] = 20
	one.tune.floors[1] = 15
	SharedRead.readLooks(Shared.writeShared(from, one), into, read)
	check(
		readTune.bands == 1
			and #readTune.aims == 1
			and #readTune.floors == 1
			and #readTune.enters == 0
			and #readTune.leaves == 0
			and readTune.aims[1] == 20
			and readTune.floors[1] == 15,
		`One band came back as {readTune.bands} with {#readTune.aims} aims and {#readTune.enters} edges`
	)

	-- An empty run: no body, no mark, no footstep and no sink
	steps.count = 0
	local empty: any = emptyShared(Shared)
	empty.run = 1
	local emptyData: buffer = Shared.writeShared(from, empty)
	local emptyRead: any = emptyShared(Shared)
	SharedRead.readBodies(emptyData, SharedRead.readLooks(emptyData, into, emptyRead), into, emptyRead, true)

	check(
		buffer.len(emptyData) == SHARED_HEADER + TUNING_HEADER,
		`An empty shared hand-in took {buffer.len(emptyData)} B, not its 35 B header and its bands' 20 B`
	)
	check(
		emptyRead.run == 1 and emptyRead.places == 0 and not emptyRead.observing,
		"An empty shared hand-in's header came back wrong"
	)
	check(intoSteps.count == 0, `An empty shared hand-in left {intoSteps.count} footsteps`)
end

return function (): (boolean, string | nil)
	local failure: string? = nil

	--[[
	    Keeps the first failed check's reason
	--]]

	local function check(passed: boolean, reason: string)
		if not passed and failure == nil then
			failure = reason
		end
	end

	shared(WireSides.sides(), check)

	if failure ~= nil then
		return false, failure
	end

	return true, nil
end
