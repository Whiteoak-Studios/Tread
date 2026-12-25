--[[
    A worker's result as it writes it, its buffer kept across runs: each
    watcher's answer, each turn's section of asks, marks and events, and
    the counts and failure that end it
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Parent.Codec.Block)
local Constants = require(script.Parent.Parent.Parent.Parent.Constants)
local Delivery = require(script.Parent.Parent.Turn.Delivery)
local Types = require(script.Parent.Parent.Config.Types.Wire)

local RECORD_BYTES: number = Constants.RECORD_BYTES
local BITS: number = 8 -- A byte's, each one slot's or one walk place's mark in a row
local U16_TOP: number = 2 ^ 16 - 1 -- The most a u16 count holds, and a u16 slot's mark for none
local ID_BYTES: number = 4 -- A key's id, a u32
local START_BYTES: number = 2 ^ 16 -- A result writer's first buffer, doubled whenever a run's result needs more
local CALLS_START: number = 64 -- The calls a log holds before it doubles

-- A worker's result: its header, each turn's section, the changes to each view it ran, each watcher's answer and the
-- text of a turn that threw
local RESULT_BYTES: number = 40
local SECTION_BYTES: number = 7 -- length u32, place u16, recipients u8, before the recipients' ids, its row of asks,
-- its row of marks and its events

-- The events of a turn, in the order its ports were called
local SEND: number = 1
local RELAYED: number = 2 -- A tap on the block just sent, its bytes that block's
local RELAYED_BYTES: number = 3 -- A tap carrying bytes of its own, which its reader hands on as RELAYED
local HEARD: number = 4
local WITHHELD_SEND: number = 5
local WITHHELD_TAP: number = 6 -- A tap on the withheld block just sent

-- A watcher's answer from Turn.watch
local UNWATCHED: number = 0 -- Its target runs no turn here
local OVERFULL: number = 1
local WATCHED: number = 2

type Writer = Types.Writer

local Result = {}

-- Errors naming a count past the u16 its field holds
local function bounded(count: number, what: string)
	if count > U16_TOP then
		error(`A relay hand-in or result holds at most {U16_TOP} {what}, not {count}`)
	end
end

--[[
    A writer for a worker's results, its buffer kept and grown across runs
--]]

function Result.writer(): Writer
	return {
		data = buffer.create(START_BYTES),
		at = 0,
		places = 0,
		rowBytes = 0,
		turns = 0,
		section = 0,
		asks = 0,
		marks = 0,
		events = 0,
		views = 0,
		viewsStart = 0,
		answers = buffer.create(CALLS_START),
		answerCount = 0,
	}
end

-- Makes room for bytes more in a writer's buffer, keeping what it holds
local function room(writer: Writer, bytes: number)
	local data: buffer = writer.data
	local needed: number = writer.at + bytes
	if needed <= buffer.len(data) then
		return
	end

	local grown: buffer = buffer.create(math.max(needed, buffer.len(data) * 2))
	buffer.copy(grown, 0, data, 0, writer.at)
	writer.data = grown
end

--[[
    Starts a writer's result for a run of a number of walk places, which
    each turn's rows of asks and marks hold a bit for
--]]

function Result.begin(writer: Writer, places: number)
	writer.at = RESULT_BYTES
	writer.places = places
	writer.rowBytes = (places + BITS - 1) // BITS
	writer.turns = 0
	writer.views = 0
	writer.viewsStart = 0
	writer.answerCount = 0
end

--[[
    A watcher's answer from Turn.watch, kept in list order: nil when its
    target runs no turn on this worker, false when the target is overfull
--]]

function Result.watch(writer: Writer, watched: boolean?)
	local count: number = writer.answerCount
	local answers: buffer = writer.answers
	if count == buffer.len(answers) then
		local grown: buffer = buffer.create(count * 2)
		buffer.copy(grown, 0, answers, 0, count)
		writer.answers = grown
		answers = grown
	end

	local answer: number = UNWATCHED
	if watched == true then
		answer = WATCHED
	elseif watched == false then
		answer = OVERFULL
	end

	buffer.writeu8(answers, count, answer)
	writer.answerCount = count + 1
end

--[[
    Starts a turn's section: the viewer's place from 1 in the worker's list
    and the ids of its recipients, the viewer then each watcher by bit, with
    empty rows of asks and marks and no events yet
--]]

function Result.turn(writer: Writer, place: number, ids: { number }, count: number)
	local rowBytes: number = writer.rowBytes
	room(writer, SECTION_BYTES + count * ID_BYTES + rowBytes * 2 + 2)

	local data: buffer = writer.data
	local section: number = writer.at
	local at: number = section + SECTION_BYTES

	buffer.writeu16(data, section + 4, place)
	buffer.writeu8(data, section + 6, count)
	for index: number = 1, count do
		buffer.writeu32(data, at, ids[index])
		at += ID_BYTES
	end

	writer.asks = at
	writer.marks = at + rowBytes
	buffer.fill(data, at, 0, rowBytes * 2)
	at += rowBytes * 2

	writer.events = at
	buffer.writeu16(data, at, 0)
	at += 2

	buffer.writeu32(data, section, at - section)
	writer.section = section
	writer.at = at
	writer.turns += 1
end

-- Sets a walk place's bit from 1 in the row of the turn being written that starts at row
local function setPlace(writer: Writer, row: number, place: number)
	if not (place >= 1 and place <= writer.places) then
		error(`A relay worker asked anti-ESP about walk place {place}, outside this run's 1 to {writer.places}`)
	end

	local index: number = place - 1
	local data: buffer = writer.data
	local at: number = row + index // BITS

	buffer.writeu8(data, at, bit32.bor(buffer.readu8(data, at), bit32.lshift(1, index % BITS)))
end

--[[
    Marks the turn's ask of anti-ESP about the slot at a walk place from 1,
    which the front replays in viewer then walk order
--]]

function Result.ask(writer: Writer, place: number)
	setPlace(writer, writer.asks, place)
end

--[[
    Marks the turn's ask about the slot at a walk place from 1 as one whose
    quiet bit was set, so it would only stamp its pair asked, which the
    front hands anti-ESP after the turn's asks in one call
--]]

function Result.mark(writer: Writer, place: number)
	setPlace(writer, writer.marks, place)
end

-- Room for an event of bytes after its kind, its kind written, and where its body starts
local function event(writer: Writer, kind: number, bytes: number): number
	room(writer, 1 + bytes)

	local at: number = writer.at
	buffer.writeu8(writer.data, at, kind)

	return at + 1
end

-- Ends the event written up to at, counting it in its turn's section
local function counted(writer: Writer, at: number)
	local data: buffer = writer.data
	local count: number = buffer.readu16(data, writer.events) + 1
	bounded(count, "events a turn")

	buffer.writeu16(data, writer.events, count)
	buffer.writeu32(data, writer.section, at - writer.section)
	writer.at = at
end

-- Writes a block's bytes behind their u16 length at at, giving where they end
local function bytesAt(writer: Writer, at: number, block: buffer): number
	local length: number = buffer.len(block)
	buffer.writeu16(writer.data, at, length)
	buffer.copy(writer.data, at + 2, block, 0, length)

	return at + 2 + length
end

-- Writes a tap block's records as their slots behind their count at at, giving where they end
local function recordsAt(writer: Writer, at: number, block: Block.Block): number
	local data: buffer = writer.data
	local records: { number } = block.records
	local count: number = block.recordCount

	buffer.writeu16(data, at, count)
	at += 2
	for index: number = 1, count do
		buffer.writeu16(data, at, records[index] // RECORD_BYTES)
		at += 2
	end

	return at
end

-- The turn's next block, as its send port was handed it
function Result.send(writer: Writer, block: buffer)
	counted(writer, bytesAt(writer, event(writer, SEND, 2 + buffer.len(block)), block))
end

--[[
    The turn's next tap on a block, its records and, when bytes is given,
    the bytes it was handed; with none, the block just sent's
--]]

function Result.relayed(writer: Writer, block: Block.Block, bytes: buffer?)
	local records: number = 2 + block.recordCount * 2

	if bytes then
		local at: number = event(writer, RELAYED_BYTES, 2 + buffer.len(bytes) + records)
		counted(writer, recordsAt(writer, bytesAt(writer, at, bytes), block))
	else
		counted(writer, recordsAt(writer, event(writer, RELAYED, records), block))
	end
end

-- The sequence the turn's last block recorded for its recipients
function Result.heard(writer: Writer, sequence: number)
	local at: number = event(writer, HEARD, 2)
	buffer.writeu16(writer.data, at, sequence)
	counted(writer, at + 2)
end

-- The turn's next withheld block, to its watchers alone
function Result.withheld(writer: Writer, block: buffer)
	counted(writer, bytesAt(writer, event(writer, WITHHELD_SEND, 2 + buffer.len(block)), block))
end

-- The turn's tap on the withheld block just sent, by its records
function Result.withheldTap(writer: Writer, block: Block.Block)
	counted(writer, recordsAt(writer, event(writer, WITHHELD_TAP, 2 + block.recordCount * 2), block))
end

--[[
    Ends a writer's result and gives it in a buffer of its exact length:
    the run's counts, the place from 1 of the viewer whose turn threw, 0 for
    none, with its error's text, and each watcher's answer
--]]

function Result.finish(
	writer: Writer,
	sent: number,
	cut: number,
	visited: number,
	rest: number,
	failed: number,
	failure: string
): buffer
	local length: number = math.min(#failure, U16_TOP)
	local answerCount: number = writer.answerCount
	room(writer, answerCount + length + (Delivery.on and Delivery.BYTES or 0))

	bounded(math.max(writer.turns, writer.views, answerCount), "turns, views or answers")

	local data: buffer = writer.data
	local at: number = writer.at
	local viewsStart: number = at
	if writer.views > 0 then
		viewsStart = writer.viewsStart
	end

	local answersStart: number = at
	buffer.copy(data, at, writer.answers, 0, answerCount)
	at += answerCount

	local failureStart: number = at
	buffer.writestring(data, at, failure, length)
	at += length

	buffer.writeu16(data, 0, writer.turns)
	buffer.writeu16(data, 2, writer.views)
	buffer.writeu16(data, 4, answerCount)
	buffer.writeu16(data, 6, writer.places)
	buffer.writeu32(data, 8, sent)
	buffer.writeu32(data, 12, cut)
	buffer.writeu32(data, 16, visited)
	buffer.writeu16(data, 20, failed)
	buffer.writeu16(data, 22, length)
	buffer.writeu32(data, 24, viewsStart)
	buffer.writeu32(data, 28, answersStart)
	buffer.writeu32(data, 32, failureStart)
	buffer.writeu32(data, 36, rest)

	if Delivery.on then
		Delivery.write(data, at)
		at += Delivery.BYTES
	end

	local result: buffer = buffer.create(at)
	buffer.copy(result, 0, data, 0, at)

	return result
end

return Result
