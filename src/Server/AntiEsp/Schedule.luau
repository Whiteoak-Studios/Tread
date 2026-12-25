--[[
    When each anti-ESP pair is next due: each test settled and scheduled,
    and the sleeper groups, timers and walks of a slice's first two steps
--]]

--!strict
--!native
local Config = require(script.Parent.Parent.Parent.Config)
local Heaps = require(script.Parent.Heaps)
local Pairs = require(script.Parent.Pairs)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.AntiEsp)

local NONE: number = Store.NONE
local WAITING: number = Store.WAITING
local TIMED: number = Store.TIMED
local TRIGGERED: number = Store.TRIGGERED
local CLEAR: number = Store.CLEAR
local HOLD: number = Store.HOLD
local HIDDEN: number = Store.HIDDEN

type Heap = Types.Heap
type Queue = Types.Queue
type ServerSettings = Config.ServerSettings
type Sight = Types.Sight
type State = State.State
type WholeState = Types.WholeState
type World = State.World

local Sights: { Sight } = Store.sights
local PairSights: { number } = Store.pairSights
local PairSlots: { number } = Store.pairSlots
local PairLying: { boolean } = Store.pairLying
local PairVerdicts: { number } = Store.pairVerdicts
local PairChecked: { number } = Store.pairChecked
local PairTicks: { number } = Store.pairTicks
local PairSeen: { number } = Store.pairSeen
local PairStamps: { number } = Store.pairStamps
local PairNext: { number } = Store.pairNext
local GroupSights: { number } = Store.groupSights
local GroupFrom: { vector } = Store.groupFrom
local GroupChecked: { number } = Store.groupChecked
local GroupStates: { number } = Store.groupStates
local GroupStamps: { number } = Store.groupStamps
local GroupFirst: { number } = Store.groupFirst
local GroupNext: { number } = Store.groupNext
local GroupPrevious: { number } = Store.groupPrevious
local FreeGroups: { number } = Store.freeGroups
local HiddenQueue: Queue = Store.hiddenQueue
local NearQueue: Queue = Store.nearQueue
local VisibleQueue: Queue = Store.visibleQueue
local Whole: WholeState = Store.whole

-- The sleepers' timers by time: a pair's id for a held retest, and a group's negated for its rate
local Timers: Heap = { ids = {}, stamps = {}, keys = {}, count = 0, stale = 0 }

local GroupTop: number = 0 -- The highest group index ever made

-- The server settings as the schedules read them, each rate as the seconds between tests
local HiddenInterval: number = 0
local NearSquared: number = 0 -- Inside which of the viewer's eye a hidden pair is retested once each server tick
local VisibleInterval: number = 0
local Hold: number = 0
local Retest: number = 0
local RetestSquared: number = 0
local LyingInterval: number = 0
local LyingHold: number = 0

local heapPush: (heap: Heap, id: number, stamp: number, key: number) -> () = Heaps.push
local heapPop: (heap: Heap) -> () = Heaps.pop
local restamp: (pair: number) -> number = Heaps.restamp
local schedule: (pair: number, queue: Queue, time: number) -> () = Heaps.schedule
local admit: (pair: number) -> () = Pairs.admit
local join: (pair: number, group: number) -> () = Pairs.join

local Schedule = {}

--[[
    Takes the server settings the schedules read, each rate as the seconds
    between tests, from the tables Config.server has already checked
--]]

function Schedule.start(server: ServerSettings)
	HiddenInterval = 1 / server.antiEsp.hiddenRate
	NearSquared = server.antiEsp.nearRadius ^ 2
	VisibleInterval = 1 / server.antiEsp.visibleRate
	Hold = server.antiEsp.hold
	Retest = server.sleepers.retest
	RetestSquared = Retest ^ 2
	LyingInterval = 1 / server.sleepers.rate
	LyingHold = server.sleepers.hold
end

--[[
    The group a viewer's sleeper pairs tested in this slice join, made at
    the first of them where the viewer stands now, which narrows how far it
    may walk before its groups are measured again
--]]

local function groupFor(index: number, sight: Sight, now: number): number
	if sight.groupSlice == Store.slice then
		return sight.group
	end

	local from: vector = sight.viewer.position
	local group: number = GroupTop + 1
	local reused: number? = table.remove(FreeGroups)

	if reused ~= nil then
		group = reused
	else
		GroupTop = group
		GroupStamps[group] = 0
	end

	local first: number = sight.groups
	GroupSights[group] = index
	GroupFrom[group] = from
	GroupChecked[group] = now
	GroupStates[group] = WAITING
	GroupFirst[group] = NONE
	GroupPrevious[group] = NONE
	GroupNext[group] = first

	if first ~= NONE then
		GroupPrevious[first] = group
		sight.margin = math.max(math.min(sight.margin, Retest - vector.magnitude(from - sight.anchor)), 0)
	else
		sight.anchor = from
		sight.margin = Retest
	end

	sight.groups = group
	sight.group = group
	sight.groupSlice = Store.slice

	return group
end

-- Every pair of a group its viewer walked past with the rate allowing goes due, and the group is spent
local function trigger(group: number)
	GroupStates[group] = TRIGGERED

	local pair: number = GroupFirst[group]
	while pair ~= NONE do
		local following: number = PairNext[pair]
		admit(pair)
		pair = following
	end
end

--[[
    Measures where a viewer stands against each of its waiting groups: one
    walked past the retest distance triggers, or waits on a timer for the
    rate when it was tested too lately, and the nearest any other comes to
    it is how far the viewer may walk before they are measured again
--]]

local function measure(sight: Sight, position: vector, now: number)
	local margin: number = math.huge
	local group: number = sight.groups

	-- Each group of the viewer's once, as the list ends at NONE
	while group ~= NONE do
		local following: number = GroupNext[group]

		if GroupStates[group] == WAITING then
			local walked: vector = position - GroupFrom[group]
			local squared: number = vector.dot(walked, walked)

			if squared <= RetestSquared then
				margin = math.min(margin, Retest - math.sqrt(squared))
			elseif now - GroupChecked[group] >= LyingInterval then
				trigger(group)
			else
				GroupStates[group] = TIMED
				heapPush(Timers, -group, GroupStamps[group], GroupChecked[group] + LyingInterval)
			end
		end

		group = following
	end

	sight.anchor = position
	sight.margin = margin
	sight.dirty = false
end

--[[
    Settles one pair's test from whether a ray was open, on the schedule's
    clock now, and schedules its next. An open ray shows it; every ray
    blocked hides it, unless it was visible and a test found it so inside
    the hold, which keeps it sent until a test after the hold. A hidden
    player pair whose target stands within the near radius is due again at
    the server tick after the one its test was aimed at, and a farther one
    at the hidden rate. A sleeper's or body's pair joins its viewer's group
    for this slice. A player pair hidden by its test before and left hidden
    on the near schedule counts as a near recheck, with the seconds since
    that test
--]]

function Schedule.settle(pair: number, open: boolean, now: number)
	local index: number = PairSights[pair]
	local sight: Sight = Sights[index]
	local target: State = Store.bodies[PairSlots[pair]]
	local lying: boolean = PairLying[pair]
	local hold: number = Hold

	if lying then
		hold = LyingHold
		Store.lyingTests += 1

		join(pair, groupFor(index, sight, now))
	end

	Store.tests += 1

	-- When it was last tested, made or moved, which a near recheck's gap runs from
	local last: number = PairChecked[pair]
	PairChecked[pair] = now

	if open then
		PairVerdicts[pair] = CLEAR
		PairSeen[pair] = now

		if lying then
			restamp(pair)
		else
			schedule(pair, VisibleQueue, now + VisibleInterval)
		end
	elseif PairVerdicts[pair] < HIDDEN and now - PairSeen[pair] <= hold then
		PairVerdicts[pair] = HOLD

		-- A sleeper or body held visible is retested once its hold has passed, as often as its rate allows
		if lying then
			heapPush(Timers, pair, restamp(pair), math.max(PairSeen[pair] + hold, now + LyingInterval))
		else
			schedule(pair, VisibleQueue, now + VisibleInterval)
		end
	else
		-- Hidden by its test before, so neither its first test nor one after a fail-open or a hold
		local recheck: boolean = PairVerdicts[pair] == HIDDEN
		PairVerdicts[pair] = HIDDEN
		Store.hiddenResults += 1

		-- From the viewer's eye to the target's root, its feet
		local offset: vector = target.position - sight.eye

		if lying then
			restamp(pair)
		elseif vector.dot(offset, offset) <= NearSquared then
			if recheck then
				Store.nearChecks += 1
				Store.nearSeconds += now - last
			end

			schedule(pair, NearQueue, PairTicks[pair] + 1)
		else
			schedule(pair, HiddenQueue, now + HiddenInterval)
		end
	end

	-- The settled test alone supplies a check age. Creation and a change of schedule also set PairChecked
	local bands: { [number]: boolean? }? = Store.checkBands
	if bands and not lying then
		local offset: vector = target.position - sight.eye
		bands[pair] = vector.dot(offset, offset) <= NearSquared
		if PairVerdicts[pair] == HOLD then
			Store.holds += 1
		end
	end
end

--[[
    A slice's first step: the sleepers' timers reached by now, a held
    pair's retest or a group's rate passing while its viewer stays away.
    Running whole, the clock is read before each, and the ones the
    deadline leaves wait at the heap's top, oldest first
--]]

function Schedule.timers(
	_: World,
	now: number,
	deadline: number,
	whole: boolean,
	clock: () -> number
): (boolean, boolean, boolean)
	local took: boolean = false

	while Timers.count > 0 and Timers.keys[1] <= now do
		if whole and clock() >= deadline then
			return true, took, true
		end

		local id: number = Timers.ids[1]
		local stamp: number = Timers.stamps[1]
		heapPop(Timers)
		took = true

		if id > 0 then
			if PairStamps[id] == stamp then
				admit(id)
			end
		elseif GroupStamps[-id] == stamp and GroupStates[-id] == TIMED then
			local group: number = -id
			local sight: Sight = Sights[GroupSights[group]]
			local walked: vector = sight.viewer.position - GroupFrom[group]

			if vector.dot(walked, walked) > RetestSquared then
				trigger(group)
			else
				GroupStates[group] = WAITING
				sight.dirty = true
			end
		end
	end

	return false, took, false
end

--[[
    A slice's second step: each viewer's walk, measured against its groups
    only once it may have walked past one. Running whole, the clock is read
    before each viewer measured, and the walk goes round sights from the
    viewer the last cut stopped at, a place sights keeps since it never
    shrinks, and from the first once a walk ends
--]]

function Schedule.walks(
	_: World,
	now: number,
	deadline: number,
	whole: boolean,
	clock: () -> number
): (boolean, boolean, boolean)
	local count: number = #Sights
	local from: number = whole and Whole.walk or 1
	local took: boolean = false

	for step: number = 0, count - 1 do
		local index: number = from + step
		if index > count then
			index -= count
		end

		local sight: Sight = Sights[index]
		if sight.live and sight.groups ~= NONE then
			local position: vector = sight.viewer.position
			local walked: vector = position - sight.anchor

			if sight.dirty or vector.dot(walked, walked) >= sight.margin * sight.margin then
				if whole and clock() >= deadline then
					Whole.walk = index

					return true, took, true
				end

				took = true
				measure(sight, position, now)
			end
		end
	end

	Whole.walk = 1

	return false, took, false
end

return Schedule
