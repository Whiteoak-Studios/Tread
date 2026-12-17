--[[
    ParallelReturn's P5 on clones of the parallel worker: payloads of each
    size sent to each count of clones, then returns of each size from one
    clone by its event and by SharedTable, each row's rounds timed
--]]

--!strict
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Pool = require(ServerScriptService.Server.Parallel.Pool)
local Summary = require(ServerScriptService.Server.Parallel.Summary)
local Timings = require(ServerScriptService.Server.Parallel.Timings)
local Work = require(ServerScriptService.Server.Parallel.Work)

local SEND_KILOBYTES: { number } = require(ServerScriptService.Server.Config.Parallel).returns.sendKilobytes
local SEND_WORKERS: { number } = require(ServerScriptService.Server.Config.Parallel).returns.sendWorkers
local RETURN_KILOBYTES: { number } = require(ServerScriptService.Server.Config.Parallel).returns.returnKilobytes
local PIECES: number = require(ServerScriptService.Server.Config.Parallel).returns.pieces
local REPEATS: number = require(ServerScriptService.Server.Config.Parallel).returns.repeats
local ROUND_WAIT: number = require(ServerScriptService.Server.Config.Parallel).returns.roundWait
local BYTES_PER_KILOBYTE: number = 1000

local Sizes = {}

-- Copies the payload into the pieces end to end, each its own exact length
local function split(payload: buffer, pieces: { buffer })
	local offset: number = 0
	for _, piece: buffer in pieces do
		local length: number = buffer.len(piece)
		buffer.copy(piece, 0, payload, offset, length)
		offset += length
	end
end

-- PIECES buffers, made once a row, whose exact lengths hold that many bytes end to end
local function piecesOf(bytes: number): { buffer }
	local pieces: { buffer } = {}
	for _, length: number in Timings.lengths(bytes, PIECES) do
		table.insert(pieces, buffer.create(length))
	end

	return pieces
end

--[[
    Sends REPEATS rounds one at a time, the first from a Heartbeat and each
    later one from the Heartbeat that found the last one in, collecting
    each once it is in. It gives the rounds in and why it stopped short,
    nil when every round was in within its own ROUND_WAIT
--]]

local function drive(send: (number) -> (), landed: (number) -> boolean, collect: () -> ()): (number, string?)
	RunService.Heartbeat:Wait()

	for round: number = 1, REPEATS do
		send(round)

		local done: boolean = Pool.within(ROUND_WAIT, function (): boolean
			return landed(round)
		end)

		if not done then
			return round - 1, `round {round} of {REPEATS} was not in within {ROUND_WAIT} s`
		end

		collect()
	end

	return REPEATS, nil
end

--[[
    P5: payloads of each size sent through SendMessage to each count of
    clones, then returns of each size from one clone, by its event and as
    strings in the marks table, each copied into PIECES exact-length
    buffers. It gives a line a row and why any row stopped short
--]]

function Sizes.sizes(): ({ string }, { string })
	local lines: { string } = {}
	local problems: { string } = {}

	local most: number = 0
	for _, count: number in SEND_WORKERS do
		most = math.max(most, count)
	end

	local stopped: string? = Pool.with(most, function (actors: { Actor }): string?
		for _, kilobytes: number in SEND_KILOBYTES do
			local payload: buffer = buffer.create(kilobytes * BYTES_PER_KILOBYTE)

			for _, count: number in SEND_WORKERS do
				local marks: SharedTable = SharedTable.new()
				local sends: { number } = {}
				local starts: { number } = {}
				local sent: number = 0

				local landed: number, short: string? = drive(function (round: number)
					sent = os.clock()
					for worker: number = 1, count do
						actors[worker]:SendMessage(Work.SEND, round, marks, payload)
					end

					table.insert(sends, os.clock() - sent)
				end, function (round: number): boolean
					return Pool.landed(marks, count, round) == count
				end, function ()
					for worker: number = 1, count do
						table.insert(starts, marks[(worker - 1) * Work.FIELDS + Work.START] - sent)
					end
				end)

				local row: string = `P5 send {kilobytes} KB to {Summary.named(count)}`
				local times: string = `send {Timings.spread(sends)}, worker start minus send {Timings.spread(starts)}`
				table.insert(lines, `{row}: {landed} of {REPEATS} rounds, {times}`)

				if short then
					table.insert(problems, `{row}: {short}`)
				end
			end
		end

		local actor: Actor = actors[1]

		for _, kilobytes: number in RETURN_KILOBYTES do
			local bytes: number = kilobytes * BYTES_PER_KILOBYTE
			local pieces: { buffer } = piecesOf(bytes)
			local marks: SharedTable = SharedTable.new()
			local fires: { number } = {}
			local arrivals: { number } = {}
			local copies: { number } = {}
			local arrived: { [number]: boolean } = {}

			-- The row's own event, destroyed after it, which ends its connection
			local event: BindableEvent = Instance.new("BindableEvent")
			event.Parent = actor
			event.Event:Connect(function (round: number, fired: number, returned: buffer)
				local at: number = os.clock()
				table.insert(arrivals, at - fired)

				split(returned, pieces)
				table.insert(copies, os.clock() - at)
				arrived[round] = true
			end)

			local landed: number, short: string? = drive(function (round: number)
				actor:SendMessage(Work.RETURN, round, bytes, event, marks)
			end, function (round: number): boolean
				return arrived[round] == true and Pool.landed(marks, 1, round) == 1
			end, function ()
				table.insert(fires, marks[Work.FINISH] - marks[Work.START])
			end)

			event:Destroy()

			local row: string = `P5 event return {kilobytes} KB`
			local fire: string = `the worker's Fire {Timings.spread(fires)}`
			local arrival: string = `arrival minus Fire {Timings.spread(arrivals)}`
			local copy: string = `copy into {PIECES} buffers {Timings.spread(copies)}`
			table.insert(lines, `{row}: {landed} of {REPEATS} rounds, {fire}, {arrival}, {copy}`)

			if short then
				table.insert(problems, `{row}: {short}`)
			end
		end

		for _, kilobytes: number in RETURN_KILOBYTES do
			local bytes: number = kilobytes * BYTES_PER_KILOBYTE
			local pieces: { buffer } = piecesOf(bytes)
			local marks: SharedTable = SharedTable.new()
			local writes: { number } = {}
			local seen: { number } = {}
			local reads: { number } = {}
			local copies: { number } = {}

			local landed: number, short: string? = drive(function (round: number)
				actor:SendMessage(Work.SHARE, round, bytes, marks)
			end, function (round: number): boolean
				return Pool.landed(marks, 1, round) == 1
			end, function ()
				local found: number = os.clock()
				local wrote: number = marks[Work.START]
				table.insert(writes, marks[Work.FINISH] - wrote)
				table.insert(seen, found - wrote)

				local began: number = os.clock()
				local text: string = marks[Work.TEXT]
				local read: number = os.clock()
				table.insert(reads, read - began)

				split(buffer.fromstring(text), pieces)
				table.insert(copies, os.clock() - read)
			end)

			local row: string = `P5 SharedTable return {kilobytes} KB`
			local write: string = `the worker's write {Timings.spread(writes)}`
			local sighting: string =
				`seen at a Heartbeat minus write {Timings.spread(seen)}, read {Timings.spread(reads)}`
			local copy: string = `copy into {PIECES} buffers {Timings.spread(copies)}`
			table.insert(lines, `{row}: {landed} of {REPEATS} rounds, {write}, {sighting}, {copy}`)

			if short then
				table.insert(problems, `{row}: {short}`)
			end
		end

		return nil
	end)

	if stopped then
		table.insert(problems, `P5 stopped short: {stopped}`)
	end

	return lines, problems
end

return Sizes
