--[[
    Anti-ESP's pairs: each made, started afresh for a new life, moved to a
    new kind, let wait in its due heap and dropped, and the sleeper group
    a lying pair's test puts it in
--]]

--!strict
--!native
local Heaps = require(script.Parent.Heaps)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.AntiEsp)

local NONE: number = Store.NONE
local DUE_NOW: number = Store.DUE_NOW
local HIDDEN_DUE: number = Store.HIDDEN_DUE
local VISIBLE_DUE: number = Store.VISIBLE_DUE
local LYING_DUE: number = Store.LYING_DUE
local HIDDEN: number = Store.HIDDEN
local UNTESTED: number = Store.UNTESTED

type Heap = Types.Heap
type Keeps = Types.Keeps
type Queue = Types.Queue
type Sight = Types.Sight
type State = State.State

local Sights: { Sight } = Store.sights
local PairSights: { number } = Store.pairSights
local PairSlots: { number } = Store.pairSlots
local PairLives: { number } = Store.pairLives
local PairLying: { boolean } = Store.pairLying
local PairVerdicts: { number } = Store.pairVerdicts
local PairChecked: { number } = Store.pairChecked
local PairSeen: { number } = Store.pairSeen
local PairAsked: { number } = Store.pairAsked
local PairStamps: { number } = Store.pairStamps
local PairHeaped: { number } = Store.pairHeaped
local PairGroups: { number } = Store.pairGroups
local PairNext: { number } = Store.pairNext
local PairPrevious: { number } = Store.pairPrevious
local FreePairs: { number } = Store.freePairs
local GroupSights: { number } = Store.groupSights
local GroupStamps: { number } = Store.groupStamps
local GroupFirst: { number } = Store.groupFirst
local GroupNext: { number } = Store.groupNext
local GroupPrevious: { number } = Store.groupPrevious
local FreeGroups: { number } = Store.freeGroups
local NowQueue: Queue = Store.nowQueue
local HiddenDue: Heap = Store.hiddenDue
local VisibleDue: Heap = Store.visibleDue
local LyingDue: Heap = Store.lyingDue
local Kept: Keeps = Store.kept

local heapPush: (heap: Heap, id: number, stamp: number, key: number) -> () = Heaps.push
local restamp: (pair: number) -> number = Heaps.restamp
local schedule: (pair: number, queue: Queue, time: number) -> () = Heaps.schedule

local Pairs = {}

-- Frees an emptied sleeper group, which no timer holds once its stamp moves on
local function dissolve(group: number)
	local sight: Sight = Sights[GroupSights[group]]
	local previous: number = GroupPrevious[group]
	local following: number = GroupNext[group]

	if previous ~= NONE then
		GroupNext[previous] = following
	else
		sight.groups = following
	end

	if following ~= NONE then
		GroupPrevious[following] = previous
	end

	if sight.group == group then
		sight.groupSlice = 0
	end

	GroupStamps[group] += 1
	GroupSights[group] = NONE
	table.insert(FreeGroups, group)
end

-- Takes a pair out of its sleeper group, freeing the group once it is empty
local function unlink(pair: number)
	local group: number = PairGroups[pair]
	if group == NONE then
		return
	end

	local previous: number = PairPrevious[pair]
	local following: number = PairNext[pair]

	if previous ~= NONE then
		PairNext[previous] = following
	else
		GroupFirst[group] = following
	end

	if following ~= NONE then
		PairPrevious[following] = previous
	end

	PairGroups[pair] = NONE

	if GroupFirst[group] == NONE then
		dissolve(group)
	end
end
Pairs.unlink = unlink

-- Puts a pair first in a sleeper group
function Pairs.join(pair: number, group: number)
	local first: number = GroupFirst[group]
	PairGroups[pair] = group
	PairPrevious[pair] = NONE
	PairNext[pair] = first

	if first ~= NONE then
		PairPrevious[first] = pair
	end

	GroupFirst[group] = pair
end

-- Frees a pair's index, its place in its viewer's targets and in its group, and every entry it held
local function release(pair: number)
	unlink(pair)
	restamp(pair)

	local sight: Sight = Sights[PairSights[pair]]
	buffer.writeu32(sight.targets, PairSlots[pair] * 4, NONE)

	PairSights[pair] = NONE
	table.insert(FreePairs, pair)
end
Pairs.release = release

--[[
    Lets one due pair wait in its due heap, unless it waits there already.
    One the relay didn't ask about on its last run, or whose target is gone
    from the states, is dropped untested
--]]

function Pairs.admit(pair: number)
	if PairHeaped[pair] ~= NONE then
		return
	end

	local target: State? = Store.bodies[PairSlots[pair]]
	if target == nil or PairAsked[pair] ~= Store.round then
		release(pair)

		return
	end

	local stamp: number = PairStamps[pair]

	if PairLying[pair] then
		heapPush(LyingDue, pair, stamp, PairChecked[pair])
		PairHeaped[pair] = LYING_DUE
	elseif PairVerdicts[pair] >= HIDDEN then
		local offset: vector = target.position - Sights[PairSights[pair]].viewer.position
		heapPush(HiddenDue, pair, stamp, vector.dot(offset, offset))
		PairHeaped[pair] = HIDDEN_DUE
	else
		heapPush(VisibleDue, pair, stamp, PairChecked[pair])
		PairHeaped[pair] = VISIBLE_DUE
	end
end

-- Drops what verdict memory keeps for a pair, whose new life, new kind or new use of its index reads none of it
local function unkeep(pair: number)
	Kept.epochs[pair] = NONE
	Kept.boxEpochs[pair] = NONE
end

-- A pair as each life starts it: hidden, never seen and due at once, its fail-open counted from now
local function fresh(pair: number, lifetime: number, lying: boolean)
	unlink(pair)

	local bands: { [number]: boolean? }? = Store.checkBands
	if bands then
		bands[pair] = nil
	end

	if Store.remembering then
		unkeep(pair)
	end

	PairLives[pair] = lifetime
	PairLying[pair] = lying
	PairVerdicts[pair] = UNTESTED
	PairChecked[pair] = Store.now
	PairSeen[pair] = -math.huge

	schedule(pair, NowQueue, DUE_NOW)
end
Pairs.fresh = fresh

--[[
    A pair whose target fell asleep or woke within its life: it keeps its
    verdict and is retested at once on its new schedule, its fail-open
    counted from now, so a sleeper long untested that wakes doesn't fail
    open before its first test as a player
--]]

function Pairs.rekind(pair: number, lying: boolean)
	PairLying[pair] = lying
	PairChecked[pair] = Store.now

	local bands: { [number]: boolean? }? = Store.checkBands
	if bands then
		bands[pair] = nil
	end

	if not lying then
		unlink(pair)
	end

	if Store.remembering then
		unkeep(pair)
	end

	schedule(pair, NowQueue, DUE_NOW)
end

-- Makes a pair for a viewer and a slot at a free index, or a new one past the highest
function Pairs.place(index: number, targets: buffer, slot: number, lifetime: number, lying: boolean): number
	local pair: number = Store.pairTop + 1
	local reused: number? = table.remove(FreePairs)

	if reused ~= nil then
		pair = reused
	else
		Store.pairTop = pair
		PairStamps[pair] = 0
		PairHeaped[pair] = NONE
		PairGroups[pair] = NONE
		PairNext[pair] = NONE
		PairPrevious[pair] = NONE
	end

	PairSights[pair] = index
	PairSlots[pair] = slot
	PairAsked[pair] = Store.round
	fresh(pair, lifetime, lying)

	buffer.writeu32(targets, slot * 4, pair)

	return pair
end

return Pairs
