--[[
    Anti-ESP's slices: each lets what has come due wait in the due heaps
    and tests them, nearest hidden pairs first, until its budget passes,
    the sleepers' and bodies' share first
--]]

--!strict
--!native
local Casts = require(script.Parent.Casts)
local Cover = require(script.Parent.Cover)
local Heaps = require(script.Parent.Heaps)
local Math = require(script.Parent.Parent.Parent.Step.Math)
local Pairs = require(script.Parent.Pairs)
local Rays = require(script.Parent.Rays)
local Schedule = require(script.Parent.Schedule)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.AntiEsp)

local NONE: number = Store.NONE
local DRAIN_CHECK: number = 16 -- Entries a drain takes between its reads of the clock while the slice runs whole

type Heap = Types.Heap
type Queue = Types.Queue
type Step = Types.Step
type WholeState = Types.WholeState
type World = State.World

local PairSlots: { number } = Store.pairSlots
local PairLying: { boolean } = Store.pairLying
local PairTicks: { number } = Store.pairTicks
local PairAsked: { number } = Store.pairAsked
local PairStamps: { number } = Store.pairStamps
local PairHeaped: { number } = Store.pairHeaped
local Queues: { Queue } = Store.queues
local NearQueue: Queue = Store.nearQueue
local HiddenDue: Heap = Store.hiddenDue
local VisibleDue: Heap = Store.visibleDue
local LyingDue: Heap = Store.lyingDue
local Whole: WholeState = Store.whole

local SliceTick: number = 0 -- The server tick whose bodies the running slice tests

-- The seconds this slice's longest test of each kind took, a sleeper's or body's and a player's, 0 before its first
local LyingLongest: number = 0
local PlayerLongest: number = 0

local heapPop: (heap: Heap) -> () = Heaps.pop
local compact: (heap: Heap) -> () = Heaps.compact
local admit: (pair: number) -> () = Pairs.admit
local release: (pair: number) -> () = Pairs.release
local aim: (pair: number, world: World) -> number = Rays.aim
local anyOpen: (count: number) -> boolean? = Casts.anyOpen
local remember: (pair: number, world: World, now: number) -> boolean? = Casts.remember
local settle: (pair: number, open: boolean, now: number) -> () = Schedule.settle

local Slice = {}

--[[
    Tests one due pair, first marking it aimed at the slice's server tick:
    casts its rays here, until the first open one, and settles it at once.
    A player pair goes to verdict memory while it is on, and it gives
    whether a kept answer settled the pair
--]]

local function test(pair: number, world: World, now: number): boolean
	PairTicks[pair] = SliceTick

	if Store.remembering and not PairLying[pair] then
		local kept: boolean? = remember(pair, world, now)
		if kept ~= nil then
			return kept
		end
	else
		local open: boolean? = anyOpen(aim(pair, world))
		if open ~= nil then
			settle(pair, open, now)
			return false
		end
	end

	-- The next drain retries an unresolved pair. Leave its verdict, check age and last clear alone
	Heaps.schedule(pair, Store.nowQueue, Store.DUE_NOW)

	return false
end

--[[
    Lets every entry at a queue's front due by now wait in its due heap,
    each one only if it is still its pair's newest. Given a deadline, it
    reads the clock before every DRAIN_CHECK entries and stops at the first
    read that finds the deadline passed, the rest left at the front. It
    gives whether it reached the end of what was due, and whether it took
    any entry
--]]

local function drain(queue: Queue, now: number, deadline: number?, clock: () -> number): (boolean, boolean)
	local ids: { number } = queue.ids
	local stamps: { number } = queue.stamps
	local times: { number } = queue.times
	local head: number = queue.head
	local tail: number = queue.tail
	local taken: number = 0

	while head <= tail and times[head] <= now do
		if deadline ~= nil and taken % DRAIN_CHECK == 0 and clock() >= deadline then
			queue.head = head

			return false, taken > 0
		end

		local pair: number = ids[head]
		if PairStamps[pair] == stamps[head] then
			admit(pair)
		end

		head += 1
		taken += 1
	end

	queue.head = head

	return true, taken > 0
end

--[[
    Tests a due heap's pairs lowest key first until the deadline, starting
    none that would end past it if it took as long as the slice's longest
    test of the heap's kind, or of the other kind while it has none, so
    only a test longer than any before it can end late. A test a kept
    answer settled casts nothing, so it says nothing of how long one that
    casts takes and stays out. It first clears the heap of stale entries
    once they outnumber the rest, and gives whether it emptied and whether
    it took any entry. One the relay has stopped asking about, or whose
    target has gone, while it waited is dropped untested
--]]

local function work(heap: Heap, world: World, now: number, deadline: number, clock: () -> number): (boolean, boolean)
	if heap.stale > heap.count - heap.stale then
		compact(heap)
	end

	local lying: boolean = heap == LyingDue
	local taken: boolean = false

	while heap.count > 0 do
		local started: number = clock()
		local longest: number = lying and LyingLongest or PlayerLongest

		if longest == 0 then
			longest = math.max(LyingLongest, PlayerLongest)
		end

		-- Until a test of either kind has taken any time, the next runs while any time is left
		if started >= deadline or started + longest > deadline then
			return false, taken
		end

		local pair: number = heap.ids[1]
		local stamp: number = heap.stamps[1]
		heapPop(heap)
		taken = true

		if PairStamps[pair] ~= stamp then
			heap.stale -= 1
		else
			PairHeaped[pair] = NONE

			if Store.bodies[PairSlots[pair]] == nil or PairAsked[pair] ~= Store.round then
				release(pair)
			elseif lying then
				test(pair, world, now)
				LyingLongest = math.max(LyingLongest, clock() - started)
			elseif not test(pair, world, now) then
				PlayerLongest = math.max(PlayerLongest, clock() - started)
			end
		end
	end

	return true, taken
end

-- The four steps in the order a slice takes them, from its first unless the slice before it was cut
local Steps: { Step } = {
	Schedule.timers,
	Schedule.walks,

	-- Each schedule's front, the near queue's by the slice's server tick and the rest by now. Running whole, each drain
	-- reads the clock every DRAIN_CHECK entries, and the drains start at the queue the last cut stopped in when it took
	-- nothing from it, else at the one after it, so no queue waits on its place in the order, and at the first once
	-- the drains end
	function (_: World, now: number, deadline: number, whole: boolean, clock: () -> number): (boolean, boolean, boolean)
		local queues: number = #Queues
		local from: number = whole and Whole.drain or 1
		local stop: number? = nil
		local took: boolean = false

		if whole then
			stop = deadline
		end

		for step: number = 0, queues - 1 do
			local at: number = (from + step - 1) % queues + 1
			local by: number = Queues[at] == NearQueue and SliceTick or now
			local finished: boolean, taken: boolean = drain(Queues[at], by, stop, clock)
			took = took or taken

			if not finished then
				Whole.drain = taken and at % queues + 1 or at

				return true, took, true
			end
		end

		Whole.drain = 1

		return false, took, false
	end,

	-- The tests: sleepers and bodies longest untested first for their share, counted from here and never past the
	-- deadline, then overdue hidden player pairs nearest first and visible ones, then sleepers and bodies again with
	-- whatever the players leave. A slice counts as cut when its deadline came before its tests began, or before their
	-- first test while one waited
	function (world: World, now: number, deadline: number, _: boolean, clock: () -> number): (boolean, boolean, boolean)
		LyingLongest = 0
		PlayerLongest = 0

		local begun: number = clock()
		local emptied: boolean, took: boolean =
			work(LyingDue, world, now, math.min(begun + Store.lyingShare, deadline), clock)
		local taken: boolean = false

		-- Whiteoak TODO: a hidden pair waits keyed by its distance when it came due, at most its fail-open time and a
		-- relay interval before it is tested or fails open; keying again by where both stand each slice would order
		-- the wait exactly, once G8 shows the order matters
		emptied, taken = work(HiddenDue, world, now, deadline, clock)
		took = took or taken

		if emptied then
			emptied, taken = work(VisibleDue, world, now, deadline, clock)
			took = took or taken
		end

		if emptied then
			emptied, taken = work(LyingDue, world, now, deadline, clock)
			took = took or taken
		end

		return not emptied, took, begun >= deadline or not (emptied or took)
	end,
}

--[[
    One slice: lets what has come due wait in the due heaps, from the
    sleepers' timers, each viewer's walk and each schedule's front, then
    tests sleepers and bodies longest untested first for their share, then
    overdue hidden player pairs nearest first and visible ones, then
    sleepers and bodies again with whatever the players leave, until budget
    seconds of the clock have passed. Running whole, its timers, walks and
    drains stop at that deadline too, and the next slice goes on from where
    they stopped, beginning at the step the deadline cut. now is the
    schedule's clock every due time is on, and tick the server tick whose
    bodies have stepped, the world's clock when left out, which each near
    hidden pair is due by, once a tick from the first slice that finds its
    tick come. It is refused inside a hold, whose asks must find the
    verdicts as the round's answers gave them
--]]

function Slice.run(budget: number, now: number, tick: number?)
	local world: World? = Store.space
	if world == nil then
		error("AntiEsp.run ran before AntiEsp.start", 2)
	elseif Store.holding then
		error("AntiEsp.run ran inside a hold, which the relay round's release ends", 2)
	elseif type(budget) ~= "number" or not (budget >= 0 and budget < math.huge) then
		error(`AntiEsp.run takes a budget in seconds of 0 or more, not {budget}`, 2)
	elseif not Math.finite(now) then
		error(`AntiEsp.run takes the schedule's clock as a finite number, not {now}`, 2)
	elseif tick ~= nil and (not Math.finite(tick) or tick % 1 ~= 0) then
		error(`AntiEsp.run takes the server tick as a whole number or nil, not {tick}`, 2)
	end

	-- The clock start was handed, which each step and its loops call from here as a local
	local clock: () -> number = Store.clock
	local deadline: number = clock() + budget
	local whole: boolean = Whole.on

	Store.now = now
	Store.slice += 1
	SliceTick = tick or world.clock
	Store.ran = true

	if Cover.pending() then
		Cover.schedule(world, deadline - budget * 0.75, clock)
	end

	-- 1) to 4) The timers, the walks, the drains and the tests, from the first unless the slice before was cut, when
	-- the slice begins at the step after the one its deadline stopped partway, or at that one when the deadline came
	-- before its first item, and goes round the four from there. The deadline ends the slice at the step it stops
	local steps: number = #Steps
	local first: number = whole and Whole.from or 1
	local cut: boolean = false
	Whole.from = 1

	for offset: number = 0, steps - 1 do
		local at: number = (first + offset - 1) % steps + 1
		local stopped: boolean, took: boolean, counted: boolean = Steps[at](world, now, deadline, whole, clock)
		cut = cut or counted

		if stopped then
			if whole then
				Whole.from = took and at % steps + 1 or at
			end

			break
		end
	end

	if cut then
		Whole.cuts += 1
	end
end

return Slice
