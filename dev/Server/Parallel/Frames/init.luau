--[[
    ParallelFrames' probe: rounds handed to Actors at PreSimulation or
    PostSimulation, by message or a ConnectParallel callback, the frame
    event each one's results were first all readable at, and its lines
--]]

--!strict
local ServerScriptService = game:GetService("ServerScriptService")

local Rounds = require(script.Rounds)
local Timings = require(ServerScriptService.Server.Parallel.Timings)
local Types = require(script.Parent.Config.Types.Frames)

local SPINS_MS: { number } = require(ServerScriptService.Server.Config.Parallel).frames.spinsMs
local PREFIX: string = "ParallelFrames" -- What each of the probe's lines begins with
local HEARTBEAT: string = Rounds.HEARTBEAT
local MESSAGE: string = Rounds.MESSAGE
local NONE: string = Rounds.NONE
local FRAME: { string } = Rounds.FRAME
local LATER: string = "later or never" -- Where a round in none of its arm's columns is counted
local SENDS: number = 2 -- The frame events a round is handed out at, a frame's first two
local LIST_SEPARATOR: string = ", "
local CLAUSE_SEPARATOR: string = "; "

-- Where a round's results may first be all in: the frame counted from its send's, 0 for that one, and the event there
local COLUMNS: { Column } = {
	{ label = "the same PostSimulation", frame = 0, event = "PostSimulation" },
	{ label = "the same Heartbeat", frame = 0, event = HEARTBEAT },
	{ label = "the next PreSimulation", frame = 1, event = "PreSimulation" },
	{ label = "the next PostSimulation", frame = 1, event = "PostSimulation" },
	{ label = "the next Heartbeat", frame = 1, event = HEARTBEAT },
}

export type Arm = Types.Arm
export type Round = Types.Round

-- How many of an arm's rounds were first all in at one column
export type Count = {
	label: string,
	count: number,
}

-- One arm's figures, every time in seconds
export type Measured = {
	sent: number, -- Rounds handed out
	counts: { Count }, -- In the line's order, the rounds later or never in last
	starts: { number }, -- Each round all in, its first worker's start less its send
	finishes: { number }, -- And its last worker's finish less its send
	heartbeats: { number }, -- Each round's send to the Heartbeat that ended its frame
	frames: { number }, -- Each round's frame, from the Heartbeat before its send to the one after
	early: number, -- Rounds all in with a worker's start before the send, which only a second clock gives
	odd: number, -- The arm's frames that didn't fire PreSimulation, PostSimulation and Heartbeat once each in that order
}

type Column = {
	label: string,
	frame: number,
	event: string,
}

local Frames = {}

-- Where the event stands in a frame's order, 0 for one the probe doesn't stamp
local function positionOf(event: string): number
	return table.find(FRAME, event) or 0
end

-- The first Heartbeat in the log from that index on, going by step, nil when the log has none that way
local function heartbeatFrom(kinds: { string }, from: number, step: number): number?
	local index: number = from
	while kinds[index] ~= nil do
		if kinds[index] == HEARTBEAT then
			return index
		end

		index += step
	end

	return nil
end

-- The arms in the order the probe runs them: a baseline at each send event, then every worker arm at each spin
function Frames.arms(): { Arm }
	local arms: { Arm } = {}
	for position: number = 1, SENDS do
		table.insert(arms, { send = FRAME[position], wake = NONE, spin = 0 })
	end

	-- A callback on an event before the send's would only take the round a frame later, so none is run
	for _, spin: number in SPINS_MS do
		for position: number = 1, SENDS do
			local send: string = FRAME[position]
			table.insert(arms, { send = send, wake = MESSAGE, spin = spin })

			for woken: number = position, #FRAME do
				table.insert(arms, { send = send, wake = FRAME[woken], spin = spin })
			end
		end
	end

	return arms
end

-- An arm's name, as its line and its problems give it
function Frames.name(arm: Arm): string
	if arm.wake == NONE then
		return `{arm.send} baseline`
	end

	local woken: string = arm.wake == MESSAGE and "a message" or `a {arm.wake} ConnectParallel`

	return `{arm.send} send woken by {woken} at {arm.spin} ms`
end

-- The columns an arm handing out at that event shows, leaving out those of the send's own frame at or before its event
function Frames.columns(send: string): { Column }
	local shown: { Column } = {}
	for _, column: Column in COLUMNS do
		if column.frame > 0 or positionOf(column.event) > positionOf(send) then
			table.insert(shown, column)
		end
	end

	return shown
end

--[[
    The label of the column a round's results were first all in at: the
    first event after its send at which every worker's was readable, by
    the Heartbeats between and its kind, or later or never for a round
    with none such, or one in none of the columns given
--]]

function Frames.landing(kinds: { string }, round: Round, workers: number, columns: { Column }): string
	local frame: number = 0

	for offset: number, count: number in round.seen do
		local event: string = kinds[round.at + offset]
		if count >= workers then
			for _, column: Column in columns do
				if column.frame == frame and column.event == event then
					return column.label
				end
			end

			return LATER
		end

		if event == HEARTBEAT then
			frame += 1
		end
	end

	return LATER
end

-- An arm's rounds counted by the column each was first all in at, in the order its line gives them
function Frames.tally(kinds: { string }, rounds: { Round }, workers: number, send: string): { Count }
	local columns: { Column } = Frames.columns(send)
	local counts: { [string]: number } = { [LATER] = 0 }
	for _, column: Column in columns do
		counts[column.label] = 0
	end

	for _, round: Round in rounds do
		local label: string = Frames.landing(kinds, round, workers, columns)
		counts[label] += 1
	end

	local tallied: { Count } = {}
	for _, column: Column in columns do
		table.insert(tallied, { label = column.label, count = counts[column.label] })
	end

	table.insert(tallied, { label = LATER, count = counts[LATER] })

	return tallied
end

-- The log's frames after its first Heartbeat that didn't fire PreSimulation, PostSimulation and Heartbeat in turn
function Frames.odd(kinds: { string }): number
	local first: number? = table.find(kinds, HEARTBEAT)
	if not first then
		return 0
	end

	local odd: number = 0
	local position: number = 0
	local expected: boolean = true

	for index: number = first + 1, #kinds do
		local event: string = kinds[index]
		position += 1

		if FRAME[position] ~= event then
			expected = false
		end

		if event == HEARTBEAT then
			if not expected then
				odd += 1
			end

			position = 0
			expected = true
		end
	end

	return odd
end

--[[
    An arm's figures from its log of frame events, their stamps and its
    rounds: where each round was first all in, its workers' first start
    and last finish from its send for those all in, and its send and its
    frame against the Heartbeats either side of it
--]]

function Frames.measure(arm: Arm, kinds: { string }, stamps: { number }, rounds: { Round }, workers: number): Measured
	local starts: { number } = {}
	local finishes: { number } = {}
	local heartbeats: { number } = {}
	local frames: { number } = {}
	local early: number = 0

	for _, round: Round in rounds do
		if #round.starts > 0 then
			local first: number = math.huge
			local last: number = -math.huge
			for worker: number, start: number in round.starts do
				first = math.min(first, start)
				last = math.max(last, round.finishes[worker])
			end

			table.insert(starts, first - round.sent)
			table.insert(finishes, last - round.sent)

			if first < round.sent then
				early += 1
			end
		end

		local closing: number? = heartbeatFrom(kinds, round.at + 1, 1)
		local opening: number? = heartbeatFrom(kinds, round.at - 1, -1)
		if closing then
			table.insert(heartbeats, stamps[closing] - round.sent)

			if opening then
				table.insert(frames, stamps[closing] - stamps[opening])
			end
		end
	end

	return {
		sent = #rounds,
		counts = Frames.tally(kinds, rounds, workers, arm.send),
		starts = starts,
		finishes = finishes,
		heartbeats = heartbeats,
		frames = frames,
		early = early,
		odd = Frames.odd(kinds),
	}
end

-- An arm's line with nothing judged, its times p50 and p95 in ms by nearest rank, a baseline's without its workers'
function Frames.line(arm: Arm, measured: Measured): string
	local head: string = `{PREFIX} {Frames.name(arm)}: {measured.sent} rounds`
	local heartbeat: string = `to that frame's Heartbeat {Timings.spread(measured.heartbeats)}`
	local frame: string = `frame {Timings.spread(measured.frames)}`

	if arm.wake == NONE then
		local clauses: { string } =
			{ `{head}, nothing handed out`, `send {heartbeat}`, frame, `{measured.odd} odd frames` }

		return table.concat(clauses, CLAUSE_SEPARATOR)
	end

	local counted: { string } = {}
	for _, count: Count in measured.counts do
		table.insert(counted, `{count.label} {count.count}`)
	end

	local landed: string = `all in at {table.concat(counted, LIST_SEPARATOR)}`
	local start: string = `send to first start {Timings.spread(measured.starts)}`
	local times: string = `{start}, to last finish {Timings.spread(measured.finishes)}, {heartbeat}`
	local flags: string = `{measured.early} started before their send, {measured.odd} odd frames`

	return table.concat({ head, landed, times, frame, flags }, CLAUSE_SEPARATOR)
end

--[[
    Runs every arm in turn, each worker arm on clones of its own, and gives
    a line an arm with nothing judged and why any arm stopped short
--]]

function Frames.run(): ({ string }, { string })
	local lines: { string } = {}
	local problems: { string } = {}

	for _, arm: Arm in Frames.arms() do
		local kinds: { string }, stamps: { number }, rounds: { Round }, workers: number, stopped: string? =
			Rounds.run(arm)
		local measured: Measured = Frames.measure(arm, kinds, stamps, rounds, workers)
		table.insert(lines, Frames.line(arm, measured))

		if stopped then
			table.insert(problems, `{Frames.name(arm)} stopped short: {stopped}`)
		end
	end

	return lines, problems
end

return Frames
