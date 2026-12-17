--[[
    The queues and heaps anti-ESP's pairs wait in for their tests, and the
    stamps that keep only each pair's newest entry in them
--]]

--!strict
--!native
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.AntiEsp)

local NONE: number = Store.NONE

type Heap = Types.Heap
type Queue = Types.Queue

local PairStamps: { number } = Store.pairStamps
local PairHeaped: { number } = Store.pairHeaped
local Dues: { Heap } = Store.dues

local Heaps = {}

--[[
    Adds an entry at a queue's back, due no sooner than the entry before
    it, first moving what is left to the front once the entries taken
    outnumber it, so its arrays never grow far past the most it has held
--]]

local function enqueue(queue: Queue, id: number, stamp: number, time: number)
	local head: number = queue.head
	local tail: number = queue.tail
	local left: number = tail - head + 1

	if head > 1 and head - 1 >= left then
		table.move(queue.ids, head, tail, 1)
		table.move(queue.stamps, head, tail, 1)
		table.move(queue.times, head, tail, 1)
		head = 1
		queue.head = 1
		tail = left
	end

	-- A recheck due before the entry ahead of it waits behind it, keeping the queue in the order drain reads it
	local times: { number } = queue.times
	if tail >= head and time < times[tail] then
		time = times[tail]
	end

	queue.ids[tail + 1] = id
	queue.stamps[tail + 1] = stamp
	times[tail + 1] = time
	queue.tail = tail + 1
end

-- Adds an entry to a heap, moving it up past every entry with a higher key
function Heaps.push(heap: Heap, id: number, stamp: number, key: number)
	local ids: { number } = heap.ids
	local stamps: { number } = heap.stamps
	local keys: { number } = heap.keys
	local index: number = heap.count + 1
	heap.count = index

	while index > 1 do
		local parent: number = index // 2
		if keys[parent] <= key then
			break
		end

		ids[index] = ids[parent]
		stamps[index] = stamps[parent]
		keys[index] = keys[parent]
		index = parent
	end

	ids[index] = id
	stamps[index] = stamp
	keys[index] = key
end

-- Puts an entry at a heap's index or below it, each lower child moving up past it
local function sift(heap: Heap, index: number, id: number, stamp: number, key: number)
	local ids: { number } = heap.ids
	local stamps: { number } = heap.stamps
	local keys: { number } = heap.keys
	local count: number = heap.count

	while index * 2 <= count do
		local child: number = index * 2
		if child < count and keys[child + 1] < keys[child] then
			child += 1
		end

		if keys[child] >= key then
			break
		end

		ids[index] = ids[child]
		stamps[index] = stamps[child]
		keys[index] = keys[child]
		index = child
	end

	ids[index] = id
	stamps[index] = stamp
	keys[index] = key
end

-- Takes a heap's lowest entry off it, its last one sifted into its place
function Heaps.pop(heap: Heap)
	local last: number = heap.count
	heap.count = last - 1

	if last > 1 then
		sift(heap, 1, heap.ids[last], heap.stamps[last], heap.keys[last])
	end
end

-- Clears a due heap of its stale entries and orders what is left again
function Heaps.compact(heap: Heap)
	local ids: { number } = heap.ids
	local stamps: { number } = heap.stamps
	local keys: { number } = heap.keys
	local kept: number = 0

	for index: number = 1, heap.count do
		local pair: number = ids[index]
		if PairStamps[pair] == stamps[index] then
			kept += 1
			ids[kept] = pair
			stamps[kept] = stamps[index]
			keys[kept] = keys[index]
		end
	end

	heap.count = kept
	heap.stale = 0

	for index: number = kept // 2, 1, -1 do
		sift(heap, index, ids[index], stamps[index], keys[index])
	end
end

--[[
    Moves a pair's stamp on, so every entry it held goes stale, counting
    the one it waits in a due heap with, and gives the new stamp
--]]

local function restamp(pair: number): number
	local heaped: number = PairHeaped[pair]
	if heaped ~= NONE then
		Dues[heaped].stale += 1
		PairHeaped[pair] = NONE
	end

	local stamp: number = PairStamps[pair] + 1
	PairStamps[pair] = stamp

	return stamp
end
Heaps.restamp = restamp

-- Gives a pair a new place on a schedule, which every older entry of its no longer holds
function Heaps.schedule(pair: number, queue: Queue, time: number)
	enqueue(queue, pair, restamp(pair), time)
end

return Heaps
