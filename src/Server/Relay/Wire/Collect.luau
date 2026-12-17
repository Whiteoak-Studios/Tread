--[[
    The front's reading of a worker's result: its counts and failure, each
    watcher's answer, each turn's recipients, asks, marks and events in
    order, and the id of each view whose changes come next
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Parent.Codec.Block)
local Constants = require(script.Parent.Parent.Parent.Parent.Constants)
local Types = require(script.Parent.Parent.Config.Types.Wire)

local RECORD_BYTES: number = Constants.RECORD_BYTES
local BITS: number = 8 -- A byte's, each one slot's or one walk place's mark in a row
local ID_BYTES: number = 4 -- A key's id, a u32

-- A worker's result: its header, each turn's section, the changes to each view it ran, each watcher's answer and the
-- text of a turn that threw
local RESULT_BYTES: number = 40
local SECTION_BYTES: number = 7 -- length u32, place u16, recipients u8, before the recipients' ids, its row of asks,
-- its row of marks and its events
local VIEW_BYTES: number = 9 -- id u32, own u16, withheld u8, facts u16, before the facts
local FACT_BYTES: number = 6 -- slot u16, marks u8, life u8, kind u8, withheld life u8
local CHANGE_BYTES: number = 4 -- tracked index u16, slot u16

-- The events of a turn, in the order its ports were called
local SEND: number = 1
local RELAYED: number = 2 -- A tap on the block just sent, its bytes that block's
local RELAYED_BYTES: number = 3 -- A tap carrying bytes of its own, which its reader hands on as RELAYED
local HEARD: number = 4
local WITHHELD_SEND: number = 5
local WITHHELD_TAP: number = 6 -- A tap on the withheld block just sent

-- A watcher's answer from Turn.watch
local OVERFULL: number = 1
local WATCHED: number = 2

type Reader = Types.Reader

-- Each block's bytes as the front hands them on, one buffer a length, reused
local Outgoing: { [number]: buffer } = {}

local Collect = {}

--[[
    A reader of workers' results, whose taps' records point into records,
    the front's own record of each slot, which holds this run's records as
    every worker's does
--]]

function Collect.reader(records: buffer): Reader
	local tap: Block.Block = Block.new()
	tap.recordData = records

	return {
		data = buffer.create(0),
		turns = 0,
		views = 0,
		answers = 0,
		places = 0,
		sent = 0,
		cut = 0,
		visited = 0,
		rest = 0,
		failed = 0,
		failure = "",
		place = 0,
		recipients = {},
		recipientCount = 0,
		block = buffer.create(0),
		sequence = 0,
		tap = tap,
		_at = 0,
		_turn = 0,
		_asks = 0,
		_marks = 0,
		_event = 0,
		_left = 0,
		_view = 0,
		_viewAt = 0,
		_viewEnd = 0,
		_answersAt = 0,
	}
end

--[[
    Opens one worker's result: its counts and failure, with its first turn
    and view next to read
--]]

function Collect.open(reader: Reader, data: buffer)
	reader.data = data
	reader.turns = buffer.readu16(data, 0)
	reader.views = buffer.readu16(data, 2)
	reader.answers = buffer.readu16(data, 4)
	reader.places = buffer.readu16(data, 6)
	reader.sent = buffer.readu32(data, 8)
	reader.cut = buffer.readu32(data, 12)
	reader.visited = buffer.readu32(data, 16)
	reader.rest = buffer.readu32(data, 36)
	reader.failed = buffer.readu16(data, 20)
	reader.failure = buffer.readstring(data, buffer.readu32(data, 32), buffer.readu16(data, 22))
	reader._at = RESULT_BYTES
	reader._turn = 0
	reader._left = 0
	reader._view = 0
	reader._viewEnd = buffer.readu32(data, 24)
	reader._answersAt = buffer.readu32(data, 28)
end

-- The answer Turn.watch gave the worker's watcher at index from 1, in its list's order
function Collect.watched(reader: Reader, index: number): boolean?
	local answer: number = buffer.readu8(reader.data, reader._answersAt + index - 1)
	if answer == WATCHED then
		return true
	elseif answer == OVERFULL then
		return false
	end

	return nil
end

--[[
    Moves to the result's next turn, false past the last: its viewer's
    place and its recipients' ids, with its asks, marks and events next to
    read
--]]

function Collect.nextTurn(reader: Reader): boolean
	if reader._turn == reader.turns then
		return false
	end

	local data: buffer = reader.data
	local section: number = reader._at
	local count: number = buffer.readu8(data, section + 6)
	local recipients: { number } = reader.recipients
	local at: number = section + SECTION_BYTES

	reader.place = buffer.readu16(data, section + 4)
	for index: number = 1, count do
		recipients[index] = buffer.readu32(data, at)
		at += ID_BYTES
	end

	for index: number = count + 1, #recipients do
		recipients[index] = nil
	end

	local rowBytes: number = (reader.places + BITS - 1) // BITS
	reader.recipientCount = count
	reader._asks = at
	reader._marks = at + rowBytes
	at += rowBytes * 2

	reader._left = buffer.readu16(data, at)
	reader._event = at + 2
	reader._at = section + buffer.readu32(data, section)
	reader._turn += 1

	return true
end

-- Fills places with each walk place from 1 whose bit is set in the turn's row that starts at row, and gives how many
local function placesIn(reader: Reader, row: number, places: { number }): number
	local data: buffer = reader.data
	local count: number = 0

	for index: number = 0, (reader.places + BITS - 1) // BITS - 1 do
		local byte: number = buffer.readu8(data, row + index)

		-- Each set bit, lowest first, cleared as it is read
		while byte ~= 0 do
			count += 1
			places[count] = index * BITS + bit32.countrz(byte) + 1
			byte = bit32.band(byte, byte - 1)
		end
	end

	return count
end

--[[
    Fills places with each walk place from 1 at which the turn asked
    anti-ESP, in walk order, the order the front replays them in, and gives
    how many; places past that count are left as they were
--]]

function Collect.asks(reader: Reader, places: { number }): number
	return placesIn(reader, reader._asks, places)
end

--[[
    Fills places with each walk place from 1 the turn marked, in walk order,
    the order the front hands their slots to anti-ESP in after the turn's
    asks, and gives how many; places past that count are left as they were
--]]

function Collect.marks(reader: Reader, places: { number }): number
	return placesIn(reader, reader._marks, places)
end

-- A buffer of exactly length bytes for the front to hand a block on in, made the first time that length is read
local function exact(length: number): buffer
	local kept: buffer? = Outgoing[length]
	if kept then
		return kept
	end

	local made: buffer = buffer.create(length)
	Outgoing[length] = made

	return made
end

-- Reads the bytes behind a u16 length at at into the reader's block, giving where they end
local function blockAt(reader: Reader, at: number): number
	local length: number = buffer.readu16(reader.data, at)
	local block: buffer = exact(length)
	buffer.copy(block, 0, reader.data, at + 2, length)
	reader.block = block

	return at + 2 + length
end

-- Reads a tap's records at at into the reader's tap block, giving where they end
local function tapAt(reader: Reader, at: number): number
	local data: buffer = reader.data
	local tap: Block.Block = reader.tap
	local records: { number } = tap.records
	local count: number = buffer.readu16(data, at)

	at += 2
	for index: number = 1, count do
		records[index] = buffer.readu16(data, at) * RECORD_BYTES
		at += 2
	end

	tap.recordCount = count

	return at
end

--[[
    Reads the turn's next event and gives its kind, 0 past the last: SEND
    and WITHHELD with the bytes in block; RELAYED and WITHHELD_TAP with the
    tap's records in tap and its bytes in block; HEARD with its sequence
--]]

function Collect.nextEvent(reader: Reader): number
	if reader._left == 0 then
		return 0
	end

	local at: number = reader._event
	local kind: number = buffer.readu8(reader.data, at)
	at += 1

	if kind == SEND or kind == WITHHELD_SEND then
		at = blockAt(reader, at)
	elseif kind == RELAYED or kind == WITHHELD_TAP then
		at = tapAt(reader, at)
	elseif kind == RELAYED_BYTES then
		at = tapAt(reader, blockAt(reader, at))
		kind = RELAYED
	elseif kind == HEARD then
		reader.sequence = buffer.readu16(reader.data, at)
		at += 2
	else
		error(`A relay worker's result holds an event of kind 1 to 6, not {kind}`)
	end

	reader._event = at
	reader._left -= 1

	return kind
end

--[[
    Moves to the result's next view and gives its id, 0 past the last, its
    changes next for applyView to read
--]]

function Collect.nextView(reader: Reader): number
	if reader._view == reader.views then
		return 0
	end

	local data: buffer = reader.data
	local at: number = reader._viewEnd
	local tracked: number = at + VIEW_BYTES + buffer.readu16(data, at + 7) * FACT_BYTES

	reader._viewAt = at
	reader._viewEnd = tracked + 4 + buffer.readu16(data, tracked + 2) * CHANGE_BYTES
	reader._view += 1

	return buffer.readu32(data, at)
end

return Collect
