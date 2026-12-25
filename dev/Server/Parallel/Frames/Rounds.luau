--[[
    ParallelFrames' runner: one arm's rounds handed to clones of its own one
    at a time, and every frame event logged with its stamp until each round
    is in or a wait runs out
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Pool = require(ServerScriptService.Server.Parallel.Pool)
local Types = require(script.Parent.Parent.Config.Types.Frames)
local Work = require(ServerScriptService.Server.Parallel.Work)

local WORKERS: number = require(ServerScriptService.Server.Config.Parallel).frames.workers
local ROUNDS: number = require(ServerScriptService.Server.Config.Parallel).frames.rounds
local ARMED_WAIT: number = require(ServerScriptService.Server.Config.Parallel).frames.armedWait
local ROUND_WAIT: number = require(ServerScriptService.Server.Config.Parallel).frames.roundWait
local ARM_WAIT: number = require(ServerScriptService.Server.Config.Parallel).frames.armWait
local MILLISECONDS: number = require(ReplicatedStorage.Shared.Dev.Frames).MILLISECONDS
local HEARTBEAT: string = "Heartbeat" -- The frame event that ends a frame
local MESSAGE: string = "message" -- An arm's wake when its workers take each round by message
local NONE: string = "none" -- A baseline arm's wake, which hands nothing out

-- The frame events the probe stamps in a frame's order, which a frame that runs as expected fires once each
local FRAME: { string } = { "PreSimulation", "PostSimulation", HEARTBEAT }

type Arm = Types.Arm
type Round = Types.Round

local Rounds = {
	FRAME = FRAME,
	HEARTBEAT = HEARTBEAT,
	MESSAGE = MESSAGE,
	NONE = NONE,
}

-- How many of the workers have connected their frame callback
local function armed(actors: { Actor }): number
	local count: number = 0
	for _, actor: Actor in actors do
		if actor:GetAttribute(Work.ARMED) == true then
			count += 1
		end
	end

	return count
end

--[[
    One arm, on clones of its own unless it is a baseline: ROUNDS rounds one
    at a time, each handed out at the arm's send event once a Heartbeat has
    passed, the store read at every frame event after until every result
    is in or ROUND_WAIT passes. It gives its log of frame events and their
    stamps, its rounds, its workers and why it stopped short, nil when it
    didn't, and takes away every connection and clone
--]]

function Rounds.run(arm: Arm): ({ string }, { number }, { Round }, number, string?)
	local workers: number = arm.wake == NONE and 0 or WORKERS
	local spin: number = arm.spin / MILLISECONDS
	local kinds: { string } = {}
	local stamps: { number } = {}
	local rounds: { Round } = {}
	local connections: { RBXScriptConnection } = {}

	local signals: { [string]: RBXScriptSignal<number> } = {
		PreSimulation = RunService.PreSimulation,
		PostSimulation = RunService.PostSimulation,
		Heartbeat = RunService.Heartbeat,
	}

	local function body(actors: { Actor }): string?
		local store: SharedTable = SharedTable.new()
		store[Work.HANDED] = 0

		if arm.wake ~= NONE and arm.wake ~= MESSAGE then
			for _, actor: Actor in actors do
				actor:SendMessage(Work.WAKE, arm.wake, spin, store)
			end

			local ready: boolean = Pool.within(ARMED_WAIT, function (): boolean
				return armed(actors) == workers
			end)

			if not ready then
				return `{armed(actors)} of {workers} workers connected their {arm.wake} callback within {ARMED_WAIT} s`
			end
		end

		local flying: Round? = nil
		local started: boolean = false
		local finished: boolean = false
		local short: string? = nil
		local never: number = 0

		-- The next round handed to every worker from this serial handler, its send stamped just before
		local function send(index: number)
			local round: Round = { sent = 0, at = index, seen = {}, starts = {}, finishes = {} }
			table.insert(rounds, round)
			local handed: number = #rounds

			round.sent = os.clock()
			if arm.wake == MESSAGE then
				for _, actor: Actor in actors do
					actor:SendMessage(Work.HAND, handed, spin, store)
				end
			elseif arm.wake ~= NONE then
				store[Work.HANDED] = handed
			end

			flying = round
		end

		-- One frame event: stamped and logged, the round in flight read, then the next round handed out at the send event
		local function step(event: string)
			local now: number = os.clock()
			table.insert(kinds, event)
			table.insert(stamps, now)

			local round: Round? = flying
			if round then
				local count: number = Pool.landed(store, workers, #rounds)
				table.insert(round.seen, count)

				if count >= workers then
					for worker: number = 1, workers do
						local base: number = (worker - 1) * Work.FIELDS
						round.starts[worker] = store[base + Work.START]
						round.finishes[worker] = store[base + Work.FINISH]
					end

					flying = nil
				elseif now - round.sent >= ROUND_WAIT then
					never += 1
					flying = nil
				end
			end

			-- The arm ends at a Heartbeat, so the last round's frame has its end in the log
			if event == HEARTBEAT then
				started = true
				finished = flying == nil and #rounds >= ROUNDS
			elseif event == arm.send and started and flying == nil and #rounds < ROUNDS then
				send(#kinds)
			end
		end

		-- Each serial handler, disconnected once the pool is done, whether the arm ended or a wait for it did
		for _, event: string in FRAME do
			table.insert(
				connections,
				signals[event]:Connect(function ()
					if finished then
						return
					end

					local stepped: boolean, thrown: any = pcall(step, event)
					if not stepped then
						short = `its {event} handler threw: {thrown}`
						finished = true
					end
				end)
			)
		end

		local done: boolean = Pool.within(ARM_WAIT, function (): boolean
			return finished
		end)

		if not done then
			return `{#rounds} of {ROUNDS} rounds were handed out within {ARM_WAIT} s`
		elseif short then
			return short
		elseif never > 0 then
			return `{never} of {#rounds} rounds had a result unseen within {ROUND_WAIT} s`
		end

		return nil
	end

	local stopped: string? = nil
	if workers > 0 then
		stopped = Pool.with(workers, body)
	else
		local ran: boolean, result: any = pcall(body, {})
		stopped = result
		if not ran then
			stopped = `it threw: {result}`
		end
	end

	for _, connection: RBXScriptConnection in connections do
		connection:Disconnect()
	end

	return kinds, stamps, rounds, workers, stopped
end

return Rounds
