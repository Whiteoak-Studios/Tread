--[[
    The calls made on the views between runs: each run at once, in process
    or queued for its worker's next hand-in, or kept while a round is out
    and run in call order at the end of its finish or drop
--]]

--!strict
--!native
local HandIns = require(script.Parent.HandIns)
local Pool = require(script.Parent.Parent.RelayWorkers.Pool)
local Store = require(script.Parent.Store)
local Turn = require(script.Parent.Turn)
local Types = require(script.Parent.Parent.Config.Types.Relay)
local Wire = require(script.Parent.Wire)

local SENT: number = Turn.SENT -- The flag a view's queries read for a slot it is sent

type Caps = Types.Caps
type Copy = Wire.Copy
type Key = Types.Key
type Pool = Pool.Pool
type Seen = Types.Seen
type Worker = Types.Worker

local Kinds: buffer = Turn.world.kinds
local Heard: { [Key]: number } = Store.heard
local Watching: { [Key]: Key } = Store.watching
local Hosts: { Worker } = Store.hosts
local Ids: { [Key]: number } = Store.ids
local Leaving: { [Key]: boolean } = Store.leaving
local Homes: { [Key]: number } = Store.homes
local Copies: { [Key]: Copy } = Store.copies
local Revealed: { [Key]: { [number]: number } } = Store.revealed
local Stale: { [Key]: boolean } = Store.stale
local Caps: Caps = Store.caps

local idOf: (key: Key) -> number = HandIns.idOf

-- The calls made while a round is out, in call order, each with what it worked out at the call
local Deferred: {
	kinds: { number },
	keys: { [number]: Key },
	slots: { number },
	values: { number },
	count: number,
} =
	{ kinds = {}, keys = {}, slots = {}, values = {}, count = 0 }

local Calls = {}

--[[
    Homes a key's view the first time Turn would make it: on the ready
    worker with the fewest views, the lowest on ties, while the workers are
    on, and in the in-process Turn otherwise. A view never moves
--]]

local function made(key: Key)
	if Homes[key] ~= nil then
		return
	end

	local home: number = 0
	local pool: Pool? = Store.workers
	if pool and Store.useWorkers then
		for index: number, host: Worker in Hosts do
			if pool:isReady(index) and (home == 0 or host.views < Hosts[home].views) then
				home = index
			end
		end
	end

	Homes[key] = home
	if home ~= 0 then
		Hosts[home].views += 1
		Copies[key] = Wire.copy()
	end
end

-- Whether a viewer's stretch of a slot belongs to the slot's current life and the viewer is sent it, which a
-- viewer watching a target, its own view set aside, never is
local function sentTo(key: Key, view: Seen, slot: number, generation: number): boolean
	return Watching[key] == nil
		and bit32.btest(buffer.readu16(view.flags, slot * 2), SENT)
		and buffer.readu8(view.generations, slot) == generation
end

-- A key's view by its home: the in-process Turn's own, or the front's copy of a worker's
local function viewAt(key: Key, home: number): Seen?
	if home == 0 then
		return Turn.view(key)
	end

	return Copies[key]
end

-- A shooter's raised rate for a viewer, through a relay tick, in the viewer's view
local function shotNearNow(key: Key, slot: number, through: number)
	local home: number? = Homes[key]
	if home == 0 then
		Turn.shotNear(key, slot, through)
	elseif home ~= nil then
		Wire.call(Hosts[home].calls, Wire.SHOT_NEAR, idOf(key), slot, through)
	end
end

Calls.shotNearNow = shotNearNow

-- A fresh pending reveal of a slot's life for every view sent it, its kind kept beside a worker's copy until the
-- worker runs the view, so the copy stays what the worker last told
local function revealNow(slot: number, generation: number)
	for key: Key, home: number in Homes do
		local view: Seen? = viewAt(key, home)
		if view and sentTo(key, view, slot, generation) then
			if home == 0 then
				Turn.reveal(key, slot)
			else
				local revealed: { [number]: number } = Revealed[key] or {}
				Revealed[key] = revealed
				revealed[slot] = buffer.readu8(Kinds, slot)
				Wire.call(Hosts[home].calls, Wire.REVEAL, idOf(key), slot, 0)
			end
		end
	end
end

Calls.revealNow = revealNow

-- Every slot a view is sent a pending reveal again, from a floor run on, its kinds kept as a reveal keeps them
local function revealAllNow(key: Key, floor: number)
	local home: number? = Homes[key]
	if home == 0 then
		Turn.revealAll(key, floor)

		return
	end

	local copy: Copy? = Copies[key]
	if home == nil or copy == nil then
		return
	end

	local revealed: { [number]: number } = Revealed[key] or {}
	Revealed[key] = revealed

	for _, slot: number in copy.tracked do
		if bit32.btest(buffer.readu16(copy.flags, slot * 2), SENT) then
			revealed[slot] = buffer.readu8(Kinds, slot)
		end
	end

	Wire.call(Hosts[home].calls, Wire.REVEAL_ALL, idOf(key), 0, floor)
end

Calls.revealAllNow = revealAllNow

-- A viewer's render distance from its next turn, its view made where Turn makes one
local function setDistanceNow(key: Key, distance: number)
	made(key)

	local home: number = Homes[key] or 0
	if home == 0 then
		Turn.setDistance(key, distance)
	else
		Wire.call(Hosts[home].calls, Wire.SET_DISTANCE, idOf(key), 0, distance)
	end
end

Calls.setDistanceNow = setDistanceNow

-- Forgets a viewer that left, its view in every worker ready, its id once its next hand-in has gone out
local function removeNow(key: Key)
	Turn.remove(key)

	local id: number? = Ids[key]
	local pool: Pool? = Store.workers
	if id ~= nil and pool then
		for index: number, host: Worker in Hosts do
			if pool:isReady(index) then
				Wire.call(host.calls, Wire.REMOVE, id, 0, 0)
			end
		end

		Leaving[key] = true
	end

	local home: number? = Homes[key]
	if home ~= nil and home ~= 0 then
		Hosts[home].views -= 1
	end

	Homes[key] = nil
	Copies[key] = nil
	Revealed[key] = nil
	Stale[key] = nil
	Heard[key] = nil
	Watching[key] = nil
	Caps.lefts[key] = nil
end

Calls.removeNow = removeNow

-- Keeps a call made while a round is out, with what it worked out at the call, for the end of the finish or drop
function Calls.defer(kind: number, key: Key?, slot: number, value: number)
	local count: number = Deferred.count + 1

	Deferred.count = count
	Deferred.kinds[count] = kind
	Deferred.keys[count] = key
	Deferred.slots[count] = slot
	Deferred.values[count] = value
end

-- Runs the calls kept while the round was out, in call order, as calls made after the run
function Calls.runDeferred()
	local count: number = Deferred.count
	Deferred.count = 0

	for index: number = 1, count do
		local kind: number = Deferred.kinds[index]
		local key: Key? = Deferred.keys[index]
		local slot: number = Deferred.slots[index]
		local value: number = Deferred.values[index]
		Deferred.keys[index] = nil

		if kind == Wire.REVEAL then
			revealNow(slot, value)
		elseif key == nil then
			error("A relay call kept while its round was out lost its viewer")
		elseif kind == Wire.SHOT_NEAR then
			shotNearNow(key, slot, value)
		elseif kind == Wire.REVEAL_ALL then
			revealAllNow(key, value)
		elseif kind == Wire.SET_DISTANCE then
			setDistanceNow(key, value)
		else
			removeNow(key)
		end
	end
end

return Calls
