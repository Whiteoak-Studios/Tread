--[[
    Probe P10's parallel check on the clones: every message sent to every
    clone from one serial stretch, P7's boxes rebuilt on each, and each
    clone's answers put back together once it has answered every message
--]]

--!strict
local ServerScriptService = game:GetService("ServerScriptService")

local Layout = require(ServerScriptService.Server.Parallel.Queries.Layout)
local Pieces = require(script.Parent.Pieces)
local Pool = require(ServerScriptService.Server.Parallel.Pool)
local Types = require(script.Parent.Parent.Config.Types.Bounds)
local Work = require(ServerScriptService.Server.Parallel.Work)

local BOXES: number = require(ServerScriptService.Server.Config.Parallel).step.boxes
local BOX_SEED: number = require(ServerScriptService.Server.Config.Parallel).step.boxSeed
local ANSWER_WAIT: number = require(ServerScriptService.Server.Config.Parallel).step.answerWait
local BOX_BYTES: number = Layout.BOX_WIDTH * Layout.VALUE_BYTES

type Figures = Types.Figures
type Message = Types.Message
type Piece = Types.Piece

local Clones = {}

--[[
    The parallel check: every message sent to every clone from one serial
    stretch, P7's boxes rebuilt on each clone, and each clone's answers put
    back together once it has answered every message, or its error kept
--]]

function Clones.check(actors: { Actor }, slots: { BasePart }, hull: Vector3, sent: buffer, figures: Figures)
	local messages: { Message } = Pieces.messages(sent)
	local boxes: number = BOXES + buffer.len(sent) // BOX_BYTES
	local pieces: { [number]: { Piece } } = {}

	-- In once it has failed or answered every message
	local function done(worker: number): boolean
		local held: { Piece }? = pieces[worker]

		return figures.failures[worker] ~= nil or (held ~= nil and #held == #messages)
	end

	Pool.answering(actors, function (worker: number, at: number, answers: buffer?, failure: string?)
		if failure then
			figures.failures[worker] = failure
		elseif answers then
			local held: { Piece } = pieces[worker] or {}
			pieces[worker] = held
			table.insert(held, { at = at, answers = answers })
		end
	end, function (events: { BindableEvent })
		for worker: number, actor: Actor in actors do
			for _, message: Message in messages do
				actor:SendMessage(
					Work.BOUNDS,
					events[worker],
					message.at,
					slots,
					hull,
					message.count,
					BOX_SEED,
					message.boxes
				)
			end
		end

		-- A Heartbeat at a time until every clone is in or ANSWER_WAIT runs out, the judge naming any silent
		Pool.within(ANSWER_WAIT, function (): boolean
			for worker: number = 1, #actors do
				if not done(worker) then
					return false
				end
			end

			return true
		end)
	end)

	for worker: number, held: { Piece } in pieces do
		if figures.failures[worker] == nil and #held == #messages then
			local whole: buffer | string = Pieces.assemble(held, boxes)
			if type(whole) == "string" then
				figures.failures[worker] = whole
			else
				figures.answers[worker] = whole
			end
		end
	end
end

return Clones
