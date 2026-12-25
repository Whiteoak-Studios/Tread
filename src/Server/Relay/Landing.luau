--[[
    The landing of a run's round: each worker's result taken in once every
    worker it went to has landed it, its turns replayed, or the round given
    up as lost, and the calls made since the run run after
--]]

--!strict
--!native
local Authorization = require(script.Parent.Authorization)
local Budget = require(script.Parent.Budget)
local Calls = require(script.Parent.Calls)
local Clocks = require(script.Parent.Clocks)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Delivery = require(script.Parent.Turn.Delivery)
local Pool = require(script.Parent.Parent.RelayWorkers.Pool)
local Replay = require(script.Parent.Replay)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.Relay)
local Wire = require(script.Parent.Wire)

local MAX_WATCHERS: number = Constants.MAX_WATCHERS
local CLOCK_AT: { [string]: number } = Clocks.CLOCK_AT -- Each section's offset in a run's clocks

type Caps = Types.Caps
type Clock = Types.Clock
type Copy = Wire.Copy
type Dispatch = Types.Dispatch
type Key = Types.Key
type Pool = Pool.Pool
type Reader = Wire.Reader
type Totals = Types.Totals
type Viewer = Types.Viewer
type Worker = Types.Worker

local Watching: { [Key]: Key } = Store.watching
local Hosts: { Worker } = Store.hosts
local Keys: { [number]: Key } = Store.keys
local Copies: { [Key]: Copy } = Store.copies
local Revealed: { [Key]: { [number]: number } } = Store.revealed
local Stale: { [Key]: boolean } = Store.stale
local RunViewers: { Viewer } = Store.runViewers
local Dispatch: Dispatch = Store.dispatch
local Totals: Totals = Store.totals
local Caps: Caps = Store.caps
local Clock: Clock = Clocks.clock

local add: (at: number, seconds: number) -> () = Clocks.add
local lap: (name: string) -> () = Clocks.lap
local clockWorker: (pool: Pool, index: number) -> () = Clocks.clockWorker
local replayTurns: (viewers: { Viewer }) -> string? = Replay.replayTurns
local runDeferred: () -> () = Calls.runDeferred
local judge: (over: boolean) -> () = Budget.judge

local Landing = {}

--[[
    Takes in the round's results: each watch's answer in viewer order, the
    copies and the counts, the returns from a spectate the workers ran, and
    then the worker turns, so a port that throws in the replay leaves the
    copies level. Gives the first failure's text, and what a port threw
--]]

local function land(viewers: { Viewer }): (string?, unknown)
	local homes: { number } = Dispatch.homes
	local places: { number } = Dispatch.places
	local targets: { number } = Dispatch.targets

	for index: number, viewer: Viewer in viewers do
		local target: Key | false = Dispatch.watched[index]
		local home: number = targets[index]
		if target ~= false and home ~= 0 and Hosts[home].failure == nil then
			local answer: boolean? = Wire.watched(Hosts[home].reader, Dispatch.ordinals[index])
			if answer == false then
				if Store.overfull == nil or index < Store.overfullAt then
					Store.overfull = target
					Store.overfullAt = index
				end
			elseif answer and Dispatch.starting[index] then
				Watching[viewer.key] = target
			end
		end
	end

	for _, host: Worker in Hosts do
		if host.round ~= 0 and host.failure == nil then
			local reader: Reader = host.reader
			local id: number = Wire.nextView(reader)

			while id ~= 0 do
				local key: Key? = Keys[id]
				if key == nil then
					error("A relay worker's result holds a view of a key the front has let go")
				end

				-- A view sent whole goes into an empty copy, as its worker's shadow of it started again
				if Stale[key] then
					Copies[key] = Wire.copy()
					Stale[key] = nil
				end

				local copy: Copy? = Copies[key]
				if copy == nil then
					error("A relay worker's result holds a view the front keeps no copy of")
				end

				Wire.applyView(reader, copy)
				Revealed[key] = nil
				id = Wire.nextView(reader)
			end

			Totals.sent += reader.sent
			Totals.cut += reader.cut
			Totals.visited += reader.visited
			Totals.rest += reader.rest
			if Delivery.on and Store.run >= Delivery.from then
				Delivery.land(reader.data)
			end
		end

		host.round = 0
	end

	-- Each viewer back from a spectate whose turn its worker took comes back to its own view
	for index: number, viewer: Viewer in viewers do
		if Dispatch.returning[index] then
			local host: Worker = Hosts[homes[index]]
			local failed: number = host.reader.failed
			if host.failure == nil and (failed == 0 or places[index] <= failed) then
				Watching[viewer.key] = nil
			end
		end
	end

	if Clock.on then
		lap("land")
	end

	local replayed: boolean, failure: unknown = pcall(replayTurns, viewers)
	if not replayed then
		return nil, failure
	end

	return failure :: string?, nil
end

--[[
    Brings the run's round in once every worker it went to has landed it,
    false until then, and true at once with none out: the watches, the
    copies, the counts, each worker turn in viewer order with its asks
    replayed, its marks handed to asked and its blocks sent and tapped, the
    calls made since the run, and last what a port threw, a turn's failure
    or an overfull target. With relay.clocks on it times each of those and
    takes in each worker's clocks. Each viewer the run's budget left is
    passed to anti-ESP in its turn's place. Under the budget the run began
    with, and no seam called since, the run's seconds and its own judge the
    run and set the worker turns the next run hands in: at a budget of 0
    all but the quarter it may leave, and otherwise every one after a run
    that handed none in
--]]

function Landing.finish(): boolean
	if not Store.out then
		return true
	end

	local pool: Pool? = Store.workers
	if not pool then
		error("A relay round was out with no workers")
	end

	for index: number, host: Worker in Hosts do
		if host.round ~= 0 then
			local result: buffer?, failure: string? = pool:landed(index, host.round)
			if result == nil and failure == nil then
				return false
			end
		end
	end

	-- A held mutation already changed the stamp, even though its effects are deferred.
	-- Check before opening any result. No view, mark, tap or block from this round may land.
	if not Authorization.current(RunViewers) then
		Authorization.rejected()
		Landing.drop()
		return true
	end

	-- The finish's laps begin where the round's wait ends, and under the run's budget so does its share of the measure,
	-- unless a seam was called since the run, whose fresh count and hand-in this run's measure never reaches
	local budget: number? = Caps.running
	if Caps.ranAfter ~= Caps.sets then
		budget = nil
	end

	local finishing: number = 0
	if budget ~= nil then
		finishing = Caps.clock()
	end

	local clocked: boolean = Clock.on
	local began: number = 0
	if clocked then
		began = os.clock()
		Clock.from = began
	end

	Store.out = false
	for index: number, host: Worker in Hosts do
		host.failure = nil

		if host.round ~= 0 then
			local result: buffer?, failure: string? = pool:landed(index, host.round)
			if result then
				Wire.open(host.reader, result)
			else
				-- Its run may have thrown before it read this run's looks and held items, so its next takes them all
				host.failure = failure
				host.resend = true
				host.sent = 0
			end

			if clocked then
				clockWorker(pool, index)
			end
		end
	end

	-- The round's waits by the main thread's clock: from the dispatch's end to the last result's landing, and on to here
	if clocked then
		if Clock.workers > 0 then
			add(CLOCK_AT.round, Clock.landed - Clock.dispatched)
			add(CLOCK_AT.waitBeat, began - Clock.landed)
		end

		lap("open")
	end

	local failure: string?, thrown: unknown = land(RunViewers)
	local overfull: Key? = Store.overfull
	Store.overfull = nil
	runDeferred()

	if clocked then
		lap("deferred")
	end

	-- The run's measure, its own seconds and the finish's, sets the worker turns the next run hands in, before the
	-- share the budget may leave: none at a budget of 0, which every run reaches, else those this run handed in times
	-- the budget over the measure, and every one after a measure of no time or a run that handed none in, which tells
	-- the next nothing
	if budget ~= nil then
		local measure: number = Caps.measured + Caps.clock() - finishing
		local handed: number = Caps.handed
		if budget == 0 then
			Caps.hand = 0
		elseif handed > 0 and measure > 0 then
			Caps.hand = math.floor(handed * budget / measure)
		else
			Caps.hand = nil
		end

		judge(Caps.left > 0 or measure > budget)
	end

	if thrown ~= nil then
		error(thrown, 0)
	elseif failure ~= nil then
		error(failure, 0)
	elseif overfull ~= nil then
		error(`{overfull.Name} has more than the {MAX_WATCHERS} watchers one target takes`, 2)
	end

	return true
end

--[[
    Gives up the run's round, as if every block in it were lost: nothing is
    sent, asked or tapped, the calls made since the run run, and each
    worker it went to sends each view it runs whole from its next run, so
    the copies start again from the workers' own views. A target the
    in-process watches found overfull is still raised. Under the budget
    the run began with, with no seam called since, a run given up counts
    over it, its measure never complete, and the worker turns the next run
    hands in stay as they were
--]]

function Landing.drop()
	if not Store.out then
		error("Relay.drop ran with no round out", 2)
	end

	Store.out = false
	if Caps.running ~= nil and Caps.ranAfter == Caps.sets then
		judge(true)
	end

	-- The timeout path can also abandon a revoked round before every result arrived.
	local revoked: boolean = not Authorization.current(RunViewers)
	for _, host: Worker in Hosts do
		if host.round ~= 0 then
			if revoked then
				Wire.call(host.calls, Wire.REJECT, 0, 0, Store.run)
			end
			host.round = 0
			host.resend = true
			host.sent = 0
		end
	end

	local overfull: Key? = Store.overfull
	Store.overfull = nil
	runDeferred()

	if overfull ~= nil then
		error(`{overfull.Name} has more than the {MAX_WATCHERS} watchers one target takes`, 2)
	end
end

return Landing
