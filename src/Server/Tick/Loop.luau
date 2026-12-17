--[[
    The tick loop's passes over its stages: each stage part timed under its
    own xpcall, the ticks a Heartbeat or a release owes run in order, a
    hold's poll and its release, and a deferred tick's rest
--]]

--!strict
--!native
local Reports = require(script.Parent.Parent.Reports)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.Tick)

local LABEL_PREFIX: string = Store.LABEL_PREFIX
local FINISH_LABEL: string = `{LABEL_PREFIX} finish` -- The profiler label of a hold's poll
local CALM_TICKS: number = 3 -- The calm ticks in a row a tick needs before it may defer its split stage
local CALM_GAP: number = 3 -- The fewest Heartbeats from a tick that ran alone to the next for it to count as calm
local RELEASED: number = Store.RELEASED
local DEFERRED: number = Store.DEFERRED

-- Lune's debug has no profiler, so the stages run unlabeled under the suite
local LABELED: boolean = debug.profilebegin ~= nil

type Heartbeats = Types.Heartbeats
type Latest = Types.Latest
type Poll = Types.Poll
type Ring = Types.Ring
type Run = Types.Run
type Stage = Types.Stage

local BetweenStages: { Stage } = Store.betweenStages
local Finishes: Ring = Store.finishes
local Beats: Heartbeats = Store.beats

local Loop = {}

-- Runs where a stage's error was raised, so its warning keeps the stage's stack
local function warnFailure(message: any)
	Store.warn(
		`The {Store.current} stage threw, and its work was dropped for the tick: {debug.traceback(tostring(message), 2)}`
	)
end

-- The same for a stage's early part, whose loss is that part's alone, since the stage's run still follows
local function warnEarly(message: any)
	local stack: string = debug.traceback(tostring(message), 2)
	Store.warn(
		`The {Store.current} stage's early part threw, losing the rest of that part, and its run still follows: {stack}`
	)
end

-- Keeps a run's time, the tick it was handed and its Heartbeat in a ring, over its oldest once the ring is full
local function record(ring: Ring, tick: number, took: number)
	-- Whiteoak TODO: a ring holds its stage's last Capacity runs, so a between stage's spans a few seconds of
	-- Heartbeats and a latest stage's more than WINDOW_SECONDS while it skips ticks; a ring sized by time would hold
	-- the whole window, once stats needs it for such a stage
	ring.times[ring.head + 1] = took
	ring.ticks[ring.head + 1] = tick
	ring.beats[ring.head + 1] = Beats.count
	ring.head = (ring.head + 1) % Store.capacity
	ring.held = math.min(ring.held + 1, Store.capacity)
	ring.last = took
end

-- One part of a stage, its run or its early part, under the stage's label and its own xpcall with the warning given,
-- giving its time and whether it ran without throwing
local function runPart(stage: Stage, run: Run, tick: number, warning: (message: any) -> ()): (number, boolean)
	Store.current = stage.name

	if LABELED then
		debug.profilebegin(stage.label)
	end

	local began: number = Store.clock()
	local ran: boolean = xpcall(run, warning, tick)
	local took: number = Store.clock() - began
	Store.current = ""

	if LABELED then
		debug.profileend()
	end

	return took, ran
end

--[[
    One stage's run, timed into its ring and under its own xpcall, so one
    that throws loses the rest of its own work, is reported as stage with
    its name, and stops nothing after it. A deferred tick's rest adds its
    early part's time, so the tick's one entry holds both, and an added
    stage's time is kept apart for the frame times to leave out
--]]

local function runStage(stage: Stage, tick: number)
	local took: number, ran: boolean = runPart(stage, stage.run, tick, warnFailure)

	if stage.early then
		took += Store.carried
		Store.carried = 0
	end

	record(stage, tick, took)

	if stage.added then
		Store.added += took
	end

	if not ran then
		Reports.fire(nil, "stage", stage.name)
	end
end

-- Whether a stage runs on a tick by its latest: always with none, else when it gives true for the tick and for none
-- of the ticks still to run after it
local function runsOn(stage: Stage, tick: number): boolean
	local latest: Latest? = stage.latest
	if latest == nil then
		return true
	elseif not latest(tick) then
		return false
	end

	for later: number = tick + 1, tick + Store.ahead do
		if latest(later) then
			return false
		end
	end

	return true
end

--[[
    One pass over a stage list from the index from on, each stage handed
    tick, a between one run only when first is true and one with a latest
    only when runsOn finds it the last tick for it. It stops after a stage
    that holds the tick, keeping where for Tick.release, and, given splits,
    at a stage with an early part, which runs in its place while the stage
    and every one after it wait for the next Heartbeat. It says whether it
    reached the end
--]]

local function pass(stages: { Stage }, from: number, tick: number, first: boolean, splits: boolean): boolean
	for index: number = from, #stages do
		local stage: Stage = stages[index]
		if (first or not stage.between) and runsOn(stage, tick) then
			local early: Run? = stage.early
			if early and splits then
				Store.parked = stages
				Store.parkedAt = index
				Store.deferred = true

				local took: number, ran: boolean = runPart(stage, early, tick, warnEarly)
				Store.carried = took

				if not ran then
					Reports.fire(nil, "stage", stage.name)
				end

				return false
			end

			runStage(stage, tick)

			if early then
				Store.heldLast = Store.holding
			end

			if Store.holding then
				Store.parked = stages
				Store.parkedAt = index + 1
				Store.parkedFirst = first

				return false
			end
		end
	end

	return true
end

--[[
    Runs the whole ticks owed, at most the catch-up, with any further whole
    ticks dropped and counted, until a stage holds the tick and leaves the
    rest owed. Each between stage runs once a Heartbeat, in the first tick
    after one, or alone handed the newest tick run when none is owed. Given
    alone, from a Heartbeat that has run nothing else, its one tick owed may
    defer, once the split is on, the ticks before it calm and the stage with
    an early part still holding the tick as its last run returned
--]]

local function advance(alone: boolean)
	local due: number = math.floor(Store.pending)
	if due <= 0 then
		if Store.fresh then
			Store.fresh = false
			pass(BetweenStages, 1, Store.ran, true, false)
		end

		return
	end

	local running: number = math.min(due, Store.catchUp)
	Store.dropped += due - running
	Store.pending -= due - running

	local lone: boolean = alone and due == 1

	for index: number = 1, running do
		local first: boolean = Store.fresh
		Store.fresh = false
		Store.pending -= 1
		Store.ran += 1
		Store.ahead = running - index

		-- The tick before was calm when it ran alone and this one began CALM_GAP Heartbeats or more after it
		Store.calm = (Store.lastAlone and Beats.count - Store.lastBeat >= CALM_GAP) and Store.calm + 1 or 0
		Store.lastAlone = lone
		Store.lastBeat = Beats.count

		if
			not pass(
				Store.stages,
				1,
				Store.ran,
				first,
				lone and Store.splitOn and Store.heldLast and Store.calm >= CALM_TICKS
			)
		then
			return
		end
	end
end
Loop.advance = advance

--[[
    Runs a deferred tick's rest at the Heartbeat after its own: the between
    stages first when no tick is owed, while the rest still waits so none of
    them may hold, then the deferred stage and every one after it with the
    ticks owed counted as a release counts them, so its latest skips it for
    a later tick as a catch-up does, then those ticks owed, the first with
    the between stages, none of them deferring
--]]

function Loop.resume()
	local stages: { Stage } = Store.parked :: { Stage }
	local at: number = Store.parkedAt
	Store.parked = nil
	Store.flags = bit32.bor(Store.flags, DEFERRED)

	-- The ticks the advance after it runs, which the deferred stage's latest looks ahead to
	Store.ahead = math.min(math.floor(Store.pending), Store.catchUp)
	if Store.ahead == 0 then
		Store.fresh = false
		pass(BetweenStages, 1, Store.ran, true, false)
	end

	Store.deferred = false

	-- A rest its latest skips keeps its early part's time as the tick's one entry
	local deferred: Stage = stages[at]
	if not runsOn(deferred, Store.ran) then
		record(deferred, Store.ran, Store.carried)
		Store.carried = 0
	end

	if pass(stages, at, Store.ran, false, false) then
		advance(false)
	end
end

--[[
    Ends the hold: the held tick's remaining stages run, then the ticks owed
    since, or the between stages alone when a Heartbeat has come since they
    ran and none is owed, none of them deferring. Nothing parked means the
    holding stage is still running, and its pass goes on once it returns
--]]

local function release()
	Store.holding = false
	Store.flags = bit32.bor(Store.flags, RELEASED)

	local stages: { Stage }? = Store.parked
	if stages == nil then
		return
	end

	Store.parked = nil

	-- The ticks the advance after it runs, which the held tick's stages with a latest look ahead to
	Store.ahead = math.min(math.floor(Store.pending), Store.catchUp)

	if pass(stages, Store.parkedAt, Store.ran, Store.parkedFirst, false) then
		advance(false)
	end
end
Loop.release = release

--[[
    Tries the hold's poll, labeled and under its own xpcall. Once it answers
    true or throws, its time goes into the finishes with the tick held, a
    throw is warned and reported as stage with the holding stage's name, and
    the hold ends
--]]

function Loop.poll(polling: Poll)
	Store.current = Store.holder

	if LABELED then
		debug.profilebegin(FINISH_LABEL)
	end

	local began: number = Store.clock()
	local ran: boolean, done: boolean? = xpcall(polling, warnFailure)
	local took: number = Store.clock() - began
	Store.current = ""

	if LABELED then
		debug.profileend()
	end

	if ran and not done then
		return
	end

	record(Finishes, Store.ran, took)

	if not ran then
		Reports.fire(nil, "stage", Store.holder)
	end

	release()
end

return Loop
