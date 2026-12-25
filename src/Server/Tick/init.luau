--[[
    The server's tick loop: a fixed-rate accumulator on Heartbeat that runs a
    few ticks a frame at most and drops the rest, each Heartbeat's work timed,
    with the members the server, its stages and the dev place call
--]]

--!strict
--!native
local RunService = game:GetService("RunService")

local Loop = require(script.Loop)
local Store = require(script.Store)
local Types = require(script.Parent.Config.Types.Tick)

local WINDOW_SECONDS: number = 10 -- How far back each stage's times are kept, the span stats reads its p95 over
local HEARTBEATS_KEPT: number = Store.HEARTBEATS_KEPT
local TICKED: number = Store.TICKED
local HELD: number = Store.HELD
local POLLED: number = Store.POLLED
local RELEASED: number = Store.RELEASED
local DEFERRED: number = Store.DEFERRED

type Entry = Types.Entry
type Latest = Types.Latest
type Poll = Types.Poll

export type Heartbeats = Types.Heartbeats
export type Ring = Types.Ring
export type Run = Types.Run
export type Stage = Types.Stage

local BetweenStages: { Stage } = Store.betweenStages
local Finishes: Ring = Store.finishes
local Beats: Heartbeats = Store.beats

local Tick = {
	TICKED = TICKED,
	HELD = HELD,
	POLLED = POLLED,
	RELEASED = RELEASED,
	DEFERRED = DEFERRED,
}

--[[
    Each Heartbeat adds the ticks its time owes at the rate, the fraction
    of one left over kept for the next, and runs them, unless the tick is
    held, when every stage, the between ones included, waits for the
    release, and a hold's poll is the Heartbeat's first work, or a deferred
    tick's rest waits, which is then its first work. All of it is timed
    into the per-Heartbeat ring with what it did, that time less the added
    stages' runs, and the Heartbeat's delta
--]]

local function frame(delta: number)
	local began: number = os.clock()
	local before: number = Store.ran
	Beats.count += 1
	Store.flags = 0
	Store.added = 0
	Store.pending += delta * Store.rate
	Store.fresh = true

	if Store.deferred then
		Loop.resume()
	elseif not Store.holding then
		Loop.advance(true)
	else
		local polling: Poll? = Store.polling
		if polling ~= nil then
			Store.flags = bit32.bor(Store.flags, POLLED)
			Loop.poll(polling)
		end
	end

	if Store.ran ~= before then
		Store.flags = bit32.bor(Store.flags, TICKED)
	end

	if Store.holding then
		Store.flags = bit32.bor(Store.flags, HELD)
	end

	local at: number = Beats.head + 1
	Beats.flags[at] = Store.flags
	Beats.head = at % HEARTBEATS_KEPT
	Beats.held = math.min(Beats.held + 1, HEARTBEATS_KEPT)
	Beats.deltas[at] = delta

	local took: number = os.clock() - began
	Beats.times[at] = took
	Beats.own[at] = took - Store.added
end

--[[
    Starts the loop at rate ticks a second on Heartbeat with the stages in
    the order given, running at most catchUp ticks a frame, each stage
    marked between once every Heartbeat, with a tick due or not, each
    given a latest on the last of a Heartbeat's or a release's ticks it
    gives true for, and at most one stage, never a between one, given an
    early part that a calm tick runs in its place while the split is on.
    The Heartbeat connection lives as long as the server, which never stops
    its tick
--]]

function Tick.start(rate: number, catchUp: number, stages: { Entry })
	if Store.started then
		error("Tick.start runs once, and it has already run", 2)
	elseif type(rate) ~= "number" or not (rate > 0 and rate < math.huge) then
		error(`Tick.start takes the rate as ticks a second above 0, not {rate}`, 2)
	elseif type(catchUp) ~= "number" or catchUp < 1 or catchUp % 1 ~= 0 then
		error(`Tick.start takes the catch-up as a whole number of ticks from 1, not {catchUp}`, 2)
	elseif type(stages) ~= "table" then
		error(`Tick.start takes its stages as a list, not a {typeof(stages)}`, 2)
	end

	Store.rate = rate
	Store.catchUp = catchUp
	Store.capacity = math.ceil(WINDOW_SECONDS * rate)
	Finishes.times = table.create(Store.capacity, 0)
	Finishes.ticks = table.create(Store.capacity, 0)
	Finishes.beats = table.create(Store.capacity, 0)

	-- The clock and warning every Tick file reads, from this file's environment so a stand-in set before start reaches them
	Store.clock = os.clock
	Store.warn = warn

	local split: boolean = false -- Whether a stage before has an early part

	for _, entry: Entry in stages do
		Store.checkStage(entry.name, entry.run, "Tick.start")

		local between: boolean? = entry.between
		if between ~= nil and type(between) ~= "boolean" then
			error(`Tick.start takes the stage {entry.name}'s between as true, false or nil, not {between}`, 2)
		end

		local latest: Latest? = entry.latest
		if latest ~= nil and type(latest) ~= "function" then
			error(`Tick.start takes the stage {entry.name}'s latest as a function or nil, not a {typeof(latest)}`, 2)
		end

		local early: Run? = entry.early
		if early ~= nil and type(early) ~= "function" then
			error(`Tick.start takes the stage {entry.name}'s early as a function or nil, not a {typeof(early)}`, 2)
		elseif early ~= nil and split then
			error(`Tick.start takes an early part on one stage at most, and {entry.name} is a second`, 2)
		elseif early ~= nil and between == true then
			error(`Tick.start takes no early part on a between stage, as {entry.name} is`, 2)
		end

		split = split or early ~= nil

		local stage: Stage = Store.newStage(entry.name, entry.run, between == true, latest, early)
		table.insert(Store.stages, stage)

		if stage.between then
			table.insert(BetweenStages, stage)
		end
	end

	Store.started = true

	-- Lives as long as the server
	RunService.Heartbeat:Connect(frame)
end

--[[
    Adds a stage to every tick from the next, directly after the stage
    named after, so it runs before whatever ran after that one. A name
    taken, or an after naming no stage, is refused
--]]

function Tick.addStage(name: string, after: string, stageRun: Run)
	if not Store.started then
		error("Tick.addStage ran before Tick.start", 2)
	end

	Store.checkStage(name, stageRun, "server:addStage")

	local at: number? = nil
	local names: { string } = {}

	for index: number, stage: Stage in Store.stages do
		table.insert(names, stage.name)

		if stage.name == after then
			at = index
		end
	end

	if at == nil then
		local known: string = table.concat(names, ", ")
		error(`server:addStage takes the name of a stage to run after, and {after} is none of {known}`, 2)
	end

	local stage: Stage = Store.newStage(name, stageRun, false)
	stage.added = true

	-- A copy, so a tick running now finishes on the list it started with
	local stages: { Stage } = table.clone(Store.stages)
	table.insert(stages, at + 1, stage)
	Store.stages = stages
end

--[[
    Holds the tick from inside a running stage: once that stage returns,
    the rest of its tick and every later tick wait for Tick.release, while
    each Heartbeat still adds the time it owes. Given a poll, each Heartbeat
    while held runs it first and ends the hold once it answers true or
    throws, a throw reported as the holding stage's, so the poll never calls
    Tick.release. Refused: a hold outside a stage, one while a deferred
    tick's rest waits, from an early part or a between stage run before the
    rest, a second one before the release, and a poll that is no function
--]]

function Tick.hold(polling: Poll?)
	if Store.current == "" then
		error("Tick.hold runs only inside a running stage", 2)
	elseif Store.deferred then
		error(`Tick.hold came from the {Store.current} stage while a deferred tick's rest waits, so it may not hold`, 2)
	elseif Store.holding then
		error(`Tick.hold came again from the {Store.current} stage while the tick is already held`, 2)
	elseif polling ~= nil and type(polling) ~= "function" then
		error(`Tick.hold takes its poll as a function or nil, not a {typeof(polling)}`, 2)
	end

	Store.holding = true
	Store.polling = polling
	Store.holder = Store.current
end

--[[
    Ends a hold: the held tick's remaining stages run, then the ticks owed
    since, at most the catch-up in all, with any further whole ticks
    dropped and counted, or the between stages alone when a Heartbeat has
    come since they ran and no tick is owed. A release before the holding
    stage returns lets its tick go straight on, and one with nothing held
    is refused
--]]

function Tick.release()
	if not Store.holding then
		error("Tick.release found no hold to release", 2)
	end

	Loop.release()
end

--[[
    The ticks run since start, which is the newest tick's number, and the
    ticks dropped since start past the catch-up of each frame or release
--]]

function Tick.counts(): (number, number)
	return Store.ran, Store.dropped
end

--[[
    The stages in the order each tick runs them, with their times and the
    tick each ran on, for stats to read. The list is the loop's own, which a
    reader leaves as it is
--]]

function Tick.stages(): { Stage }
	return Store.stages
end

--[[
    Each hold's poll call that ended it, its time and the tick it held, in a
    ring of its own beside the stages', which a reader leaves as it is
--]]

function Tick.finishes(): Ring
	return Finishes
end

--[[
    The loop's whole work each Heartbeat, its time by os.clock() and what it
    did, in a ring of its own whose count numbers the Heartbeats every other
    ring's entries carry, which a reader leaves as it is
--]]

function Tick.heartbeats(): Heartbeats
	return Beats
end

--[[
    The newest Heartbeat's time less the added stages' runs, 0 before the
    first, and a fresh list of that time for each Heartbeat from the newest
    back while their deltas summed stay within WINDOW_SECONDS, the newest
    always in it, which a reader may sort
--]]

function Tick.frameTimes(): (number, { number })
	local times: { number } = {}
	local span: number = 0

	for back: number = 1, Beats.held do
		local index: number = (Beats.head - back) % HEARTBEATS_KEPT + 1
		span += Beats.deltas[index]

		if span > WINDOW_SECONDS and back > 1 then
			break
		end

		table.insert(times, Beats.own[index])
	end

	return times[1] or 0, times
end

-- Whether a stage has held the tick and nothing has released it yet, or a deferred tick's rest waits for the next
-- Heartbeat, so the newest tick's work is not all done
function Tick.holding(): boolean
	return Store.holding or Store.deferred
end

--[[
    Sets whether a calm tick may defer from the next tick: the stage with an
    early part runs that part in its place, and its run with every stage
    after it waits for the next Heartbeat. Off, no early part runs and each
    tick runs whole, while a rest already waiting still runs at the next
    Heartbeat. It is off from start
--]]

function Tick.useSplit(on: boolean)
	if type(on) ~= "boolean" then
		error(`Tick.useSplit takes true or false, not {on}`, 2)
	end

	Store.splitOn = on
end

-- Whether a calm tick may defer, as Tick.useSplit last set it
function Tick.splitOn(): boolean
	return Store.splitOn
end

return Tick
