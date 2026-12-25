--[[
    A relay worker's result round-trips through its writer and the front's
    reader with every field at its edges, with the view copies its changes
    keep level, then a second run's changes after a slot is let go
--]]

--!strict
local WireSides = require("../../Fixtures/Relay/WireSides")

local SLOTS: number = 4096 -- Constants.SLOTS
local TOP_SLOT: number = SLOTS - 1
local RECORD_BYTES: number = 16
local U16_TOP: number = 2 ^ 16 - 1
local U32_TOP: number = 2 ^ 32 - 1
local MAX_BLOCK: number = 896 -- Constants.MAX_RELAY_BYTES, the block pool's largest
local TAP_BLOCK: number = U16_TOP -- Constants.TAP_BLOCK_BYTES, a tap frame's largest block
local HEADER_BLOCK: number = 9 -- An empty block's header alone
local RECIPIENTS: number = 32 -- A target and Constants.MAX_WATCHERS watchers
local VIEWERS: number = 300
local FAILURE_LENGTH: number = 1000

local differs: (s: WireSides.Sides, copy: any, from: any) -> string? = WireSides.differs
local pattern: (length: number, seed: number) -> buffer = WireSides.pattern
local tapOf: (slots: { number }) -> any = WireSides.tapOf
local view: () -> any = WireSides.view

type Check = (boolean, string) -> ()
type Sides = WireSides.Sides

--[[
    A worker's result at its edges: asks and marks from walk place 1 to
    4,096, each row apart from the other, the marks refused outside the
    run's places, a turn with a target's 32 recipients, the largest block
    and tap block, every event kind, a turn with none, each watch answer, a
    long failure, the u32 counts at their tops, and view changes from slots
    0 and 4,095; then a second run's changes after a slot is let go, over
    zero places
--]]

local function result(s: Sides, check: Check)
	local Writer: any = s.Writer
	local Reader: any = s.Reader
	local Copies: any = s.Copies
	local Format: any = s.Format
	local Turn: any = s.Turn
	local writer: any = Writer.writer()
	local ids: { number } = {}
	for index: number = 1, RECIPIENTS - 1 do
		ids[index] = index
	end

	ids[RECIPIENTS] = U32_TOP

	local asked: { number } = { 1, 8, 9, 4000, SLOTS }
	local marked: { number } = { 1, 2, 7, 4095, SLOTS } -- Both edges asked too, so neither row reads the other's bits
	local largest: buffer = pattern(MAX_BLOCK, 6)
	local header: buffer = pattern(HEADER_BLOCK, 7)
	local tapped: buffer = pattern(TAP_BLOCK, 8)
	local withheld: buffer = pattern(MAX_BLOCK, 9)
	local everySlot: { number } = {}
	for slot: number = 0, TOP_SLOT do
		everySlot[slot + 1] = slot
	end

	Writer.begin(writer, SLOTS)
	Writer.watch(writer, nil)
	Writer.watch(writer, false)
	Writer.watch(writer, true)

	Writer.turn(writer, 1, ids, RECIPIENTS)
	for _, place: number in asked do
		Writer.ask(writer, place)
	end

	for _, place: number in marked do
		Writer.mark(writer, place)
	end

	check(
		not pcall(Writer.mark, writer, 0) and not pcall(Writer.mark, writer, SLOTS + 1),
		"A mark outside the run's walk places was taken"
	)

	Writer.send(writer, largest)
	Writer.relayed(writer, tapOf({ 0, TOP_SLOT, 5 }), nil)
	Writer.heard(writer, U16_TOP)
	Writer.send(writer, header)
	Writer.relayed(writer, tapOf(everySlot), tapped)
	Writer.heard(writer, 0)
	Writer.withheld(writer, withheld)
	Writer.withheldTap(writer, tapOf({ TOP_SLOT }))
	Writer.withheld(writer, header)

	Writer.turn(writer, VIEWERS, { 9 }, 1)

	local first: any = view()
	first.own = TOP_SLOT
	first.withheld = { flags = buffer.create(SLOTS), lives = buffer.create(SLOTS) }
	first.tracked = { 0, TOP_SLOT, 7 }
	buffer.writeu16(first.flags, 0, Turn.SENT)
	buffer.writeu8(first.generations, 0, 255)
	buffer.writeu8(first.kinds, 0, 3)
	buffer.writeu16(first.flags, TOP_SLOT * 2, Turn.OWN)
	buffer.writeu8(first.generations, TOP_SLOT, 15)
	buffer.writeu16(first.flags, 7 * 2, Turn.SENT)
	buffer.writeu8(first.kinds, 7, 1)
	buffer.writeu8(first.withheld.flags, 0, Turn.WITHHELD)
	buffer.writeu8(first.withheld.lives, 0, 255)

	local second: any = view()
	local firstShadow: any = Copies.copy()
	local secondShadow: any = Copies.copy()
	Copies.view(writer, 1, first, firstShadow)
	Copies.view(writer, U32_TOP, second, secondShadow)

	local failure: string = string.rep("x", FAILURE_LENGTH)
	local data: buffer = Writer.finish(writer, U32_TOP, 0, 123, U32_TOP - 1, VIEWERS, failure)

	local records: buffer = buffer.create(SLOTS * RECORD_BYTES)
	local reader: any = Reader.reader(records)
	Reader.open(reader, data)

	check(
		reader.turns == 2 and reader.views == 2 and reader.answers == 3,
		"The result's counts of turns, views and answers came back wrong"
	)
	check(
		reader.places == SLOTS
			and reader.sent == U32_TOP
			and reader.cut == 0
			and reader.visited == 123
			and reader.rest == U32_TOP - 1,
		"The result's run counts came back wrong"
	)
	check(reader.failed == VIEWERS and reader.failure == failure, "The result's failure came back wrong")
	check(
		Reader.watched(reader, 1) == nil and Reader.watched(reader, 2) == false and Reader.watched(reader, 3) == true,
		"The watch answers came back wrong"
	)

	check(Reader.nextTurn(reader), "The result's first turn wasn't there")
	check(
		reader.place == 1 and reader.recipientCount == RECIPIENTS,
		"The first turn's place or recipients came back wrong"
	)
	for index: number, id: number in ids do
		check(reader.recipients[index] == id, `Recipient {index} came back {reader.recipients[index]}, not {id}`)
	end

	-- A list longer than the asks, whose entry past them the read must leave alone
	local places: { number } = { 0, 0, 0, 0, 0, -1 }
	check(Reader.asks(reader, places) == #asked, "The first turn's asks came back another count")
	for index: number, expected: number in asked do
		check(places[index] == expected, `Ask {index} came back at walk place {places[index]}, not {expected}`)
	end

	check(places[#asked + 1] == -1, "The read of the asks wrote past their count")

	local marks: { number } = { 0, 0, 0, 0, 0, -1 }
	check(Reader.marks(reader, marks) == #marked, "The first turn's marks came back another count")
	for index: number, expected: number in marked do
		check(marks[index] == expected, `Mark {index} came back at walk place {marks[index]}, not {expected}`)
	end

	check(marks[#marked + 1] == -1, "The read of the marks wrote past their count")

	-- Each event in order: its kind, then its bytes, records or sequence
	local events: { { any } } = {
		{ Format.SEND, largest },
		{ Format.RELAYED, largest, { 0, TOP_SLOT, 5 } },
		{ Format.HEARD, U16_TOP },
		{ Format.SEND, header },
		{ Format.RELAYED, tapped, everySlot },
		{ Format.HEARD, 0 },
		{ Format.WITHHELD, withheld },
		{ Format.WITHHELD_TAP, withheld, { TOP_SLOT } },
		{ Format.WITHHELD, header },
	}

	for index: number, expected: { any } in events do
		local kind: number = Reader.nextEvent(reader)
		check(kind == expected[1], `Event {index} came back of kind {kind}, not {expected[1]}`)

		if kind == Format.HEARD then
			check(reader.sequence == expected[2], `Event {index}'s sequence came back {reader.sequence}`)
		else
			check(
				buffer.tostring(reader.block) == buffer.tostring(expected[2]),
				`Event {index}'s bytes came back otherwise`
			)
		end

		local slots: { number }? = expected[3]
		if slots then
			check(
				reader.tap.recordCount == #slots and reader.tap.recordData == records,
				`Event {index}'s tap came back otherwise`
			)
			for at: number, slot: number in slots do
				check(reader.tap.records[at] == slot * RECORD_BYTES, `Event {index}'s record {at} came back otherwise`)
			end
		end
	end

	check(Reader.nextEvent(reader) == 0, "The first turn came back with an event past its last")
	check(
		Reader.nextTurn(reader) and reader.place == VIEWERS and reader.recipients[1] == 9,
		"The second turn came back wrong"
	)
	check(
		#reader.recipients == 1
			and Reader.asks(reader, places) == 0
			and Reader.marks(reader, places) == 0
			and Reader.nextEvent(reader) == 0,
		"The empty turn came back with something in it"
	)
	check(not Reader.nextTurn(reader), "The result came back with a turn past its last")

	local firstCopy: any = Copies.copy()
	local secondCopy: any = Copies.copy()
	check(Reader.nextView(reader) == 1, "The first view's id came back wrong")
	Reader.applyView(reader, firstCopy)
	check(Reader.nextView(reader) == U32_TOP, "The second view's id came back wrong")
	Reader.applyView(reader, secondCopy)
	check(Reader.nextView(reader) == 0, "The result came back with a view past its last")

	for name: string, pair: { any } in
		{ first = { firstCopy, first }, second = { secondCopy, second }, shadow = { firstShadow, first } }
	do
		local why: string? = differs(s, pair[1], pair[2])
		check(why == nil, `The {name} view's copy differs: {why}`)
	end

	-- Slot 0 let go as untrack lets it go, slot 7 revealed as another kind, over a run of no places
	first.tracked = { 7, TOP_SLOT }
	buffer.writeu16(first.flags, 0, 0)
	buffer.writeu8(first.withheld.flags, 0, 0)
	buffer.writeu8(first.kinds, 7, 2)
	first.own = nil

	Writer.begin(writer, 0)
	Copies.view(writer, 1, first, firstShadow)
	Reader.open(reader, Writer.finish(writer, 0, 0, 0, 0, 0, ""))

	check(
		reader.places == 0 and reader.rest == 0 and reader.failed == 0 and reader.failure == "",
		"The second result's header came back wrong"
	)
	check(
		not Reader.nextTurn(reader) and Reader.nextView(reader) == 1,
		"The second result's turns or view came back wrong"
	)
	Reader.applyView(reader, firstCopy)

	local why: string? = differs(s, firstCopy, first)
	check(why == nil, `The view's copy after its slot was let go differs: {why}`)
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

	result(WireSides.sides(), check)

	if failure ~= nil then
		return false, failure
	end

	return true, nil
end
