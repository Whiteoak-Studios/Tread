--[[
    Probe P10's pieces: the boxes each clone is sent split into messages of
    at most the piece size, and a clone's answers to its messages put back
    together at their boxes
--]]

--!strict
local ServerScriptService = game:GetService("ServerScriptService")

local Layout = require(ServerScriptService.Server.Parallel.Queries.Layout)
local Types = require(script.Parent.Parent.Config.Types.Bounds)

local BOXES: number = require(ServerScriptService.Server.Config.Parallel).step.boxes
local PIECE_BYTES: number = require(ServerScriptService.Server.Config.Parallel).step.pieceBytes
local BOX_BYTES: number = Layout.BOX_WIDTH * Layout.VALUE_BYTES
local ANSWER_BYTES: number = Layout.OVERLAP_WIDTH * Layout.VALUE_BYTES

type Message = Types.Message
type Piece = Types.Piece

local Pieces = {}

--[[
    The messages each clone is sent: the first rebuilds P7's boxes and
    carries the first of the recorded boxes after them, and the rest carry
    the remainder, each at most PIECE_BYTES of boxes
--]]

function Pieces.messages(sent: buffer): { Message }
	local most: number = math.max(1, PIECE_BYTES // BOX_BYTES) * BOX_BYTES
	local total: number = buffer.len(sent)
	local messages: { Message } = {}
	local offset: number = 0

	repeat
		local length: number = math.min(most, total - offset)
		local piece: buffer = buffer.create(length)
		buffer.copy(piece, 0, sent, offset, length)

		local first: boolean = offset == 0
		table.insert(messages, {
			at = first and 0 or BOXES + offset // BOX_BYTES,
			count = first and BOXES or 0,
			boxes = piece,
		})

		offset += length
	until offset >= total

	return messages
end

--[[
    A clone's answers to its messages put back at their boxes, in whatever
    order they came, or why they don't cover the boxes it was sent
--]]

function Pieces.assemble(pieces: { Piece }, boxes: number): buffer | string
	local whole: buffer = buffer.create(boxes * ANSWER_BYTES)
	local held: number = 0

	for _, piece: Piece in pieces do
		local offset: number = piece.at * ANSWER_BYTES
		local length: number = buffer.len(piece.answers)
		if offset < 0 or offset + length > buffer.len(whole) then
			local answered: string = `{length // ANSWER_BYTES} answers from box {piece.at + 1}`
			return `{answered} run past the {boxes} boxes it was sent`
		end

		buffer.copy(whole, offset, piece.answers)
		held += length
	end

	if held ~= buffer.len(whole) then
		return `its answers held {held // ANSWER_BYTES} of the {boxes} boxes it was sent`
	end

	return whole
end

return Pieces
