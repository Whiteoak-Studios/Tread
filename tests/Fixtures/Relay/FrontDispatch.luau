--[[
    The remote case's front at work: its dispatch at Turn.ready, the views
    it makes and the calls it queues for its workers, and the Wire, call
    logs and result readers it works them through
--]]

--!strict
local RemoteSides = require("./RemoteSides")

local WORKERS: number = RemoteSides.workers
local SLOTS: number = RemoteSides.slots
local ROW_BYTES: number = SLOTS // 8
local FREE: number = RemoteSides.free -- Anti-ESP's kind for a slot nothing takes
local RESEND_RUN: number = 11 -- Each worker sends every view it runs whole from here, as after a lost result

type Model = RemoteSides.Model
type Side = RemoteSides.Side
type Front = RemoteSides.Front

local FrontDispatch = {}

--[[
    Hands the front the Wire and Taps of the workers' side, and a call log
    and a reader of results for each worker
--]]

function FrontDispatch.attach(front: Front, workers: Side)
	local tread: any = workers.globals.game:GetService("ReplicatedStorage").Packages.Tread
	front.Wire = workers.globals.require(tread.Server.Relay.Wire)
	front.Taps = workers.Taps
	for worker: number = 1, WORKERS do
		front.calls[worker] = front.Wire.calls()
		front.readers[worker] = front.Wire.reader(front.real.world.records)
	end
end

--[[
    The first kind of call a worker takes that no run queued, or nil when
    every kind was
--]]

function FrontDispatch.unqueued(front: Front): number?
	for kind: number = front.Wire.SHOT_NEAR, front.Wire.REMOVE do
		if not front.queued[kind] then
			return kind
		end
	end

	return nil
end

--[[
    The id the front gives a key, made the first time it is seen
--]]

local function idOf(front: Front, key: any): number
	local id: number? = front.ids[key]
	if id then
		return id
	end

	front.nextId += 1
	front.ids[key] = front.nextId
	front.keys[front.nextId] = key

	return front.nextId
end

--[[
    A key's view made as Turn makes one: its copy, and its worker, the one
    pinned or the one with the fewest views
--]]

local function made(front: Front, key: any)
	if front.copies[key] == nil then
		front.copies[key] = front.Wire.copy()
	end

	if front.homes[key] == nil then
		local home: number? = front.pinned[key]
		if home == nil then
			home = 1
			for worker: number = 2, WORKERS do
				if front.views[worker] < front.views[home] then
					home = worker
				end
			end
		end

		front.homes[key] = home
		front.views[home] += 1
	end

	idOf(front, key)
end
FrontDispatch.made = made

--[[
    Queues one call for a key's worker, counting its kind
--]]

function FrontDispatch.queue(front: Front, worker: number, kind: number, key: any, slot: number, value: number)
	front.Wire.call(front.calls[worker], kind, idOf(front, key), slot, value)
	front.queued[kind] = (front.queued[kind] or 0) + 1
end

--[[
    The front's dispatch at Turn.ready: views made and homed in list order,
    each worker's list of the viewers it hosts and the watchers of its
    targets and its own, latest and back as the front's loops work them
    out, both hand-ins, the rounds delivered, and every view's copy brought
    level from the results
--]]

function FrontDispatch.dispatch(front: Front, viewers: { any })
	local Wire: any = front.Wire
	local world: any = front.real.world
	local model: Model = front.model

	for _, viewer: any in viewers do
		made(front, viewer.key)
		if viewer.target ~= nil then
			idOf(front, viewer.target)
		end
	end

	-- Each watcher goes to its target's worker, whose answer counts, and to its own, so its view is made there
	local lists: { { number } } = {}
	local ordinals: { number } = {}
	for worker: number = 1, WORKERS do
		lists[worker] = {}
		ordinals[worker] = 0
	end

	front.index = {}
	front.answerFrom = {}
	front.placeOf = {}
	front.expected = {}

	for index: number, viewer: any in viewers do
		local key: any = viewer.key
		local target: any = viewer.target
		front.index[viewer] = index

		if target == nil then
			local list: { number } = lists[front.homes[key]]
			table.insert(list, index)
			front.placeOf[index] = #list

			if front.watching[key] ~= nil then
				front.expected[index] = front.heard[key] or 0
			end
		else
			local starting: boolean = front.watching[key] ~= target
			front.expected[index] = starting and (front.heard[key] or 0) or 0

			for worker: number = 1, WORKERS do
				if worker == front.homes[target] or worker == front.homes[key] then
					table.insert(lists[worker], index)
					ordinals[worker] += 1
					if worker == front.homes[target] then
						front.answerFrom[index] = { worker, ordinals[worker] }
					end
				end
			end
		end
	end

	-- Anti-ESP's export for the whole list, as AntiEsp.answers lays it out
	local kinds: buffer = buffer.create(SLOTS)
	local teams: buffer = buffer.create(SLOTS * 8)
	local visible: buffer = buffer.create(#viewers * ROW_BYTES)
	local quiet: buffer = buffer.create(#viewers * ROW_BYTES)
	for slot: number = 0, SLOTS - 1 do
		buffer.writeu8(kinds, slot, model.kinds[slot] or FREE)
		buffer.writef64(teams, slot * 8, model.teams[slot] or 0 / 0)
	end

	for index: number, viewer: any in viewers do
		local hidden: { [number]: boolean } = model.hidden[viewer.key] or {}
		local quieted: { [number]: boolean } = model.quiet[viewer.key] or {}
		for slot: number = 0, model.top do
			local at: number = (index - 1) * ROW_BYTES + slot // 8
			local bit: number = bit32.lshift(1, slot % 8)
			if not hidden[slot] then
				buffer.writeu8(visible, at, bit32.bor(buffer.readu8(visible, at), bit))
			end

			if quieted[slot] then
				buffer.writeu8(quiet, at, bit32.bor(buffer.readu8(quiet, at), bit))
			end
		end
	end

	-- The looks and Invisible marks set since the last run, and the held items this run's walk changed
	local snapshot: any = front.snapshot
	local looks: { number } = {}
	local helds: { number } = {}
	for slot: number = 0, SLOTS - 1 do
		local lookVersion: number = buffer.readu16(world.lookVersions, slot * 2)
		local life: number = buffer.readu8(world.lookLives, slot)
		local invisible: number = buffer.readu8(world.invisible, slot)
		if
			lookVersion ~= buffer.readu16(snapshot.lookVersions, slot * 2)
			or life ~= buffer.readu8(snapshot.lookLives, slot)
			or invisible ~= buffer.readu8(snapshot.invisible, slot)
		then
			table.insert(looks, slot)
			buffer.writeu16(snapshot.lookVersions, slot * 2, lookVersion)
			buffer.writeu8(snapshot.lookLives, slot, life)
			buffer.writeu8(snapshot.invisible, slot, invisible)
		end

		local heldVersion: number = buffer.readu16(world.heldVersions, slot * 2)
		if heldVersion ~= buffer.readu16(snapshot.heldVersions, slot * 2) then
			table.insert(helds, slot)
			buffer.writeu16(snapshot.heldVersions, slot * 2, heldVersion)
		end
	end

	local observed: { number } = {}
	for _, key: any in front.observed do
		table.insert(observed, idOf(front, key))
	end

	local header: { [string]: number } = front.header
	local shared: buffer = Wire.writeShared(world, {
		run = header.run,
		tick = header.tick,
		elapsed = header.elapsed,
		wire = header.wire,
		tune = front.tuning,
		places = header.places,
		looks = looks,
		lookCount = #looks,
		helds = helds,
		heldCount = #helds,
		observing = front.Taps.observing,
		observed = observed,
		observedCount = #observed,
		kinds = kinds,
		teams = teams,
	})

	front.round += 1
	for worker: number, list: { number } in lists do
		local hands: { any } = {}
		for place: number, index: number in list do
			local viewer: any = viewers[index]
			local key: any = viewer.key
			local target: any = viewer.target
			local slot: number? = viewer.slot
			local expected: number? = front.expected[index]
			local targetId: number? = nil
			local traffic: number = 0
			if target ~= nil then
				targetId = front.ids[target]
			else
				traffic = front.ports.traffic(key)
			end

			local team: number = 0 / 0
			if slot ~= nil and model.teams[slot] ~= nil then
				team = model.teams[slot]
			end

			hands[place] = {
				id = front.ids[key],
				slot = slot,
				target = targetId,
				position = viewer.position,
				look = viewer.look,
				acknowledged = viewer.acknowledged,
				received = viewer.received,
				sequence = expected or 0,
				back = target == nil and expected ~= nil,
				traffic = traffic,
				team = team,
				row = (index - 1) * ROW_BYTES,
			}
		end

		local resend: boolean = header.run == RESEND_RUN
		front.pool:send(
			worker,
			front.round,
			shared,
			Wire.writeOwn(front.calls[worker], hands, #hands, visible, quiet, resend)
		)
		front.calls[worker].count = 0

		if resend then
			for key: any, home: number in front.homes do
				if home == worker then
					front.stale[key] = true
				end
			end
		end
	end

	front.pool:deliver()

	for worker: number = 1, WORKERS do
		local result: buffer?, failure: string? = front.pool:landed(worker, front.round)
		if result == nil then
			error(`Worker {worker}'s round {front.round} failed: {failure}`)
		end

		local reader: any = front.readers[worker]
		Wire.open(reader, result)
		front.totals[1] += reader.sent
		front.totals[2] += reader.cut
		front.totals[3] += reader.visited
		front.totals[4] += reader.rest
		front.turned[worker] += reader.turns

		local id: number = Wire.nextView(reader)
		while id ~= 0 do
			local key: any = front.keys[id]
			if front.stale[key] and front.copies[key] then
				front.copies[key] = Wire.copy()
				front.stale[key] = nil
				front.resent += 1
			end

			local copy: any = front.copies[key]
			if copy then
				Wire.applyView(reader, copy)
			end

			id = Wire.nextView(reader)
		end
	end
end

return FrontDispatch
