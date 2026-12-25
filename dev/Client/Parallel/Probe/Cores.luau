--[[
    P6 on the client: the loop sized and timed serially, each worker count's
    batches sent at one Heartbeat and collected at a later one, then each
    landing arm's callbacks held on one pool of workers
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local InterpretedLoop = require(script.Parent.Parent.Parent.InterpretedLoop)
local Lines = require(script.Parent.Parent.Lines)
local ParallelConfig = require(script.Parent.Parent.Parent.Config).parallel
local Work = require(script.Parent.Parent.Work)

local Pool = require(script.Parent.Pool)

local WORKERS: { number } = ParallelConfig.cores.workers
local REPEATS: number = ParallelConfig.cores.repeats
local WORK_MS: number = ParallelConfig.cores.workMs
local BYTES: number = ParallelConfig.cores.bytes
local TRIAL_PASSES: number = ParallelConfig.cores.trialPasses
local TRIALS: number = ParallelConfig.cores.trials
local BATCH_WAIT: number = ParallelConfig.cores.batchWait
local RUN_WAIT: number = ParallelConfig.cores.runWait
local LANDING_EVENTS: { string } = ParallelConfig.landing.events
local LANDING_WORKERS: number = ParallelConfig.landing.workers
local HOLD_MS: number = ParallelConfig.landing.holdMs
local LANDING_FRAMES: number = ParallelConfig.landing.frames
local LANDING_SECONDS: number = ParallelConfig.landing.seconds
local MILLISECONDS: number = require(ReplicatedStorage.Shared.Dev.Frames).MILLISECONDS

local SIGNALS: { [string]: RBXScriptSignal<number> } = Work.signals()

local Cores = {}

-- Counts each frame event into the counters from a serial handler of its own, giving what disconnects them all
local function countEvents(counters: SharedTable): () -> ()
	local connections: { RBXScriptConnection } = {}
	for _, name: string in Work.EVENTS do
		counters[name] = 0
		table.insert(
			connections,
			SIGNALS[name]:Connect(function ()
				counters[name] += 1
			end)
		)
	end

	return function ()
		for _, connection: RBXScriptConnection in connections do
			connection:Disconnect()
		end
	end
end

--[[
    Sizes the loop to about WORK_MS on this client, from the fastest of
    TRIALS timed runs of TRIAL_PASSES passes, then times it REPEATS times
    run serially on the main thread. It gives the passes and each run's
    seconds, and errors when the sizing runs took no time to measure
--]]

local function serial(): (number, { number })
	local data: buffer = buffer.create(BYTES)
	local fastest: number = math.huge

	for _ = 1, TRIALS do
		local began: number = os.clock()
		InterpretedLoop(data, TRIAL_PASSES)
		fastest = math.min(fastest, os.clock() - began)
	end

	if not (fastest > 0 and fastest < math.huge) then
		error(`{TRIALS} sizing runs of {TRIAL_PASSES} passes gave no time to size the loop by`, 0)
	end

	local passes: number = math.max(1, math.round(TRIAL_PASSES * WORK_MS / MILLISECONDS / fastest))
	local times: { number } = table.create(REPEATS, 0)

	for run: number = 1, REPEATS do
		local began: number = os.clock()
		InterpretedLoop(data, passes)
		times[run] = os.clock() - began
	end

	return passes, times
end

-- How many of the first that many workers' marks show the round
local function landed(marks: SharedTable, workers: number, round: number): number
	local landedCount: number = 0
	for worker: number = 1, workers do
		if marks[(worker - 1) * Work.FIELDS + Work.ROUND] == round then
			landedCount += 1
		end
	end

	return landedCount
end

-- The batch in the marks, sent at that os.clock(), and whether it was in at the Heartbeat after the send
local function batchOf(marks: SharedTable, workers: number, sent: number, byNext: boolean): Lines.Batch
	local starts: { number } = table.create(workers, 0)
	local finishes: { number } = table.create(workers, 0)

	for worker: number = 1, workers do
		local base: number = (worker - 1) * Work.FIELDS
		starts[worker] = marks[base + Work.START]
		finishes[worker] = marks[base + Work.FINISH]
	end

	return { sent = sent, starts = starts, finishes = finishes, byNext = byNext }
end

--[[
    From one Heartbeat connection, sends that many workers the batch at one
    Heartbeat and collects it at a later one, until REPEATS batches are in.
    It gives the batches in and why it stopped short, nil when it didn't,
    and takes away the connection and every clone whatever happened
--]]

local function batches(workers: number, passes: number, live: () -> boolean): ({ Lines.Batch }, string?)
	local landedBatches: { Lines.Batch } = {}
	local connection: RBXScriptConnection? = nil

	local stopped: string? = Pool.run(workers, live, function (actors: { Actor }): string?
		local marks: SharedTable = SharedTable.new()
		local round: number = 0 -- The batch in flight, or the last one in
		local flying: boolean = false
		local beat: number = 0
		local sentBeat: number = 0
		local sent: number = 0
		local finished: boolean = false
		local short: string? = nil

		-- One Heartbeat's turn: the batch in flight collected once every worker's round shows, then the next sent
		local function turn()
			beat += 1

			if flying then
				local count: number = landed(marks, workers, round)
				if count < workers then
					if os.clock() - sent >= BATCH_WAIT then
						short = `batch {round} had {count} of {workers} workers in after {BATCH_WAIT} s`
						finished = true
					end

					return
				end

				table.insert(landedBatches, batchOf(marks, workers, sent, beat == sentBeat + 1))
				flying = false
			end

			if #landedBatches >= REPEATS then
				finished = true
				return
			end

			-- Every worker is sent the batch from this one Heartbeat's serial phase
			round += 1
			sentBeat = beat
			sent = os.clock()

			for _, actor: Actor in actors do
				actor:SendMessage(Work.CORES, round, passes, BYTES, marks)
			end

			flying = true
		end

		-- Disconnected below, once the batches are in or the wait for them ends
		connection = RunService.Heartbeat:Connect(function ()
			if finished then
				return
			end

			local turned: boolean, thrown: any = pcall(turn)
			if not turned then
				short = `a Heartbeat's turn threw: {thrown}`
				finished = true
			end
		end)

		local what: string = `sending {REPEATS} batches to {Lines.named(workers)}`
		local waited: string? = Pool.within(what, RUN_WAIT, live, function (): boolean
			return finished
		end)

		if waited then
			return `{waited}, with {#landedBatches} in`
		end

		return short
	end)

	local made: RBXScriptConnection? = connection
	if made then
		made:Disconnect()
	end

	return landedBatches, stopped
end

--[[
    One landing arm on the workers: each one's callbacks on the event hold
    their thread, read every frame event's count and read them again once
    synchronized, until that many of the event fire or its seconds pass. It
    gives each worker's samples, the events counted, and why it stopped
    short, nil when it didn't
--]]

local function land(actors: { Actor }, event: string, live: () -> boolean): ({ { number } }, number, string?)
	local counters: SharedTable = SharedTable.new()
	local stopCounting: () -> () = countEvents(counters)

	local ran: boolean, samples: any, events: any, short: any = pcall(function (): ({ { number } }, number, string?)
		for _, actor: Actor in actors do
			actor:SendMessage(Work.LAND, event, HOLD_MS / MILLISECONDS, counters)
		end

		local fired: number? = Pool.counted(counters, event, LANDING_FRAMES, LANDING_SECONDS, live)
		local collected: { { number } }, failure: string? = Pool.collect(actors, live)
		if fired == nil then
			return collected, 0, `the window closed during the {event} arm`
		end

		return collected, fired, failure
	end)

	-- The counting goes whatever the arm did
	stopCounting()

	if not ran then
		return {}, 0, `it threw: {samples}`
	end

	return samples, events, short
end

-- P6: the loop timed serially, each worker count's batches, then each landing arm on one pool of workers
function Cores.measure(live: () -> boolean): ({ string }, string?)
	local passes: number, times: { number } = serial()
	local counts: { Lines.Measured } = {}

	for _, workers: number in WORKERS do
		local got: { Lines.Batch }, stopped: string? = batches(workers, passes, live)
		table.insert(counts, Lines.measure(workers, REPEATS, got))

		if stopped then
			return { Lines.counts(times, passes, counts) }, `{Lines.named(workers)} stopped short: {stopped}`
		end
	end

	local clauses: { string } = { Lines.counts(times, passes, counts) }
	local stopped: string? = Pool.run(LANDING_WORKERS, live, function (actors: { Actor }): string?
		for _, event: string in LANDING_EVENTS do
			local samples: { { number } }, events: number, short: string? = land(actors, event, live)
			if short then
				return `the {event} arm stopped short: {short}`
			end

			table.insert(clauses, Lines.landing(event, samples, events))
		end

		return nil
	end)

	return clauses, stopped
end

return Cores
