--[[
    The workers' side of a run: each key's id, every worker's own hand-in
    written beside the shared one, and the round sent to each ready worker
--]]

--!strict
--!native
local Clocks = require(script.Parent.Clocks)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Pool = require(script.Parent.Parent.RelayWorkers.Pool)
local Slots = require(script.Parent.Parent.Slots)
local Store = require(script.Parent.Store)
local Taps = require(script.Parent.Parent.Taps)
local Turn = require(script.Parent.Turn)
local Types = require(script.Parent.Parent.Config.Types.Relay)
local Wire = require(script.Parent.Wire)

local SLOTS: number = Constants.SLOTS
local ROW_BYTES: number = Wire.ROW_BYTES -- A viewer's row of anti-ESP's answers
local NO_TEAM: number = 0 / 0 -- A hand's team for a viewer with no slot, which equals no team

type Answers = Types.Answers
type Caps = Types.Caps
type Clock = Types.Clock
type Dispatch = Types.Dispatch
type Hand = Wire.Hand
type Key = Types.Key
type Pool = Pool.Pool
type Ports = Types.Ports
type Viewer = Types.Viewer
type Worker = Types.Worker
type World = Turn.World

local World: World = Turn.world
local LookVersions: buffer = World.lookVersions
local LookLives: buffer = World.lookLives
local HeldVersions: buffer = World.heldVersions
local HeldLengths: buffer = World.heldLengths
local Invisible: buffer = World.invisible
local Heard: { [Key]: number } = Store.heard
local Hosts: { Worker } = Store.hosts
local Ids: { [Key]: number } = Store.ids
local Keys: { [number]: Key } = Store.keys
local Leaving: { [Key]: boolean } = Store.leaving
local Homes: { [Key]: number } = Store.homes
local Stale: { [Key]: boolean } = Store.stale
local RunViewers: { Viewer } = Store.runViewers
local Dispatch: Dispatch = Store.dispatch
local Header: Wire.Shared = Store.header
local Marked: buffer = Store.marked
local Caps: Caps = Store.caps
local Ports: Ports = Store.ports
local Clock: Clock = Clocks.clock

local lap: (name: string) -> () = Clocks.lap
local trim: <T>(list: { T }, count: number) -> () = Store.trim

local NextId: number = 0 -- The last id given, which no other key is ever given
local Round: number = 0 -- The rounds sent since start
local One: { Key } = {} -- A list of one key

local HandIns = {}

-- A key's id, given the first time a hand-in or a result needs it
local function idOf(key: Key): number
	local kept: number? = Ids[key]
	if kept then
		return kept
	end

	NextId += 1
	Ids[key] = NextId
	Keys[NextId] = key

	return NextId
end

HandIns.idOf = idOf

-- Puts every slot whose look, Invisible mark or held item was ever set in the header's marks, for a worker whose
-- world missed a run or never had one
local function everything()
	local looks: number, helds: number = 0, 0

	for slot: number = 0, SLOTS - 1 do
		if
			buffer.readu16(LookVersions, slot * 2) ~= 0
			or buffer.readu8(LookLives, slot) ~= 0
			or buffer.readu8(Invisible, slot) ~= 0
			or buffer.readu8(Store.invisibleTouched, slot) ~= 0
		then
			looks += 1
			Header.looks[looks] = slot
		end

		if buffer.readu16(HeldVersions, slot * 2) ~= 0 or buffer.readu8(HeldLengths, slot) ~= 0 then
			helds += 1
			Header.helds[helds] = slot
		end
	end

	Header.lookCount = looks
	Header.heldCount = helds
end

-- The hand kept for a place in a worker's list, made the first time the list is that long
local function handAt(hands: { Hand }, place: number): Hand
	local kept: Hand? = hands[place]
	if kept then
		return kept
	end

	local fresh: Hand = {
		id = 0,
		slot = nil,
		target = nil,
		position = vector.zero,
		look = nil,
		acknowledged = 0,
		received = 0,
		sequence = 0,
		back = false,
		zoomed = false,
		missed = false,
		traffic = 0,
		team = 0,
		row = 0,
		delay = 0,
	}
	hands[place] = fresh

	return fresh
end

--[[
    A viewer as its worker's hand-in carries it: what the front's watch
    loop or turn loop would hand its watch or turn, Volt's traffic and
    whether the budget left it the run before for one whose turn runs, the
    team of its own slot, and its row of anti-ESP's answers by its place in
    the run's viewers

    @ run | the run being dispatched, and traffic the port that counts a
    viewer's bytes
--]]

local function fill(hand: Hand, viewer: Viewer, at: number, teams: buffer, run: number, traffic: (key: Key) -> number)
	local key: Key = viewer.key
	local target: Key? = viewer.target
	local slot: number? = viewer.slot

	hand.id = idOf(key)
	hand.slot = slot
	hand.position = viewer.position
	hand.look = viewer.look
	hand.acknowledged = viewer.acknowledged
	hand.received = viewer.received
	hand.row = (at - 1) * ROW_BYTES
	hand.sequence = 0
	hand.back = false
	hand.zoomed = viewer.zoomed == true
	hand.delay = viewer.delay or 0
	hand.missed = false
	hand.traffic = 0

	-- A slot the slot table never has goes as it is, so the worker's turn refuses it as the in-process one does
	hand.team = NO_TEAM
	if slot ~= nil and Slots.valid(slot) then
		hand.team = buffer.readf64(teams, slot * 8)
	end

	-- A target with no view gets no id, as 0, which no key has and whose watch finds nothing
	if target ~= nil then
		hand.target = 0
		if Homes[target] ~= nil then
			hand.target = idOf(target)
		end

		if Dispatch.starting[at] then
			hand.sequence = Heard[key] or 0
		end
	else
		hand.target = nil
		hand.traffic = traffic(key)
		hand.missed = Caps.lefts[key] == run - 1

		if Dispatch.returning[at] then
			hand.back = true
			hand.sequence = Heard[key] or 0
		end
	end
end

--[[
    Sends the run's round: anti-ESP's answers for the run's viewers, the
    shared hand-in, carrying every slot's look and held item for a worker
    that missed a run, and each ready worker's own, even with no viewer,
    so its world never falls behind
--]]

function HandIns.dispatch(pool: Pool, viewers: { Viewer })
	local clocked: boolean = Clock.on
	local answers: Answers = Ports.answersOf(viewers)
	if clocked then
		lap("answers")
	end

	local header: Wire.Shared = Header
	local run: number = Store.run
	local traffic: (key: Key) -> number = Ports.traffic

	for index: number, host: Worker in Hosts do
		if pool:isReady(index) and (host.resend or host.sent ~= run - 1) then
			everything()
			break
		end
	end

	header.run = run
	header.tick = Store.runTick
	header.elapsed = Store.elapsed
	header.wire = Store.tickWire
	header.observing = Taps.observing
	header.observedCount = 0
	header.kinds = answers.kinds
	header.teams = answers.teams

	-- Only a viewer handed in can be one of a turn's recipients, so only those are named as observed
	if Taps.observing then
		for _, viewer: Viewer in viewers do
			One[1] = viewer.key
			if Taps.observes(One, 1) then
				header.observedCount += 1
				header.observed[header.observedCount] = idOf(viewer.key)
			end
		end
	end

	local shared: buffer = Wire.writeShared(World, header)
	if clocked then
		lap("shared")
	end

	-- Every hand-in written before any goes out, so a port that throws on the way leaves no round out and loses no mark
	-- or call
	for index: number, host: Worker in Hosts do
		if pool:isReady(index) then
			local hands: { Hand } = host.hands
			for place: number = 1, host.count do
				fill(handAt(hands, place), host.list[place], host.places[place], answers.teams, run, traffic)
			end

			host.own = Wire.writeOwn(host.calls, hands, host.count, answers.visible, answers.quiet, host.resend)
		end
	end

	buffer.fill(Marked, 0, 0)
	header.lookCount = 0

	-- The list as it is sent, which the finish reads in its order however the caller's own list changes meanwhile
	table.move(viewers, 1, #viewers, 1, RunViewers)
	trim(RunViewers, #viewers)

	if clocked then
		lap("own")
	end

	Round += 1
	for index: number, host: Worker in Hosts do
		host.round = 0

		if pool:isReady(index) then
			local sent: boolean, failure: unknown = pcall(pool.send, pool, index, Round, shared, host.own)

			-- A send that throws gives the round up, each worker already sent it sending its views whole next
			if not sent then
				for _, other: Worker in Hosts do
					if other.round ~= 0 then
						other.round = 0
						other.resend = true
					end
				end

				error(failure, 0)
			end

			host.calls.count = 0
			host.round = Round
			host.sent = run

			-- From this hand-in on its worker sends each view whole the next time it runs it
			if host.resend then
				host.resend = false
				for key: Key, home: number in Homes do
					if home == index then
						Stale[key] = true
					end
				end
			end
		end
	end

	-- A key removed and not handed in again lets its id go now that every worker has been sent its removal
	for key: Key in Leaving do
		local id: number? = Ids[key]
		if id ~= nil and Homes[key] == nil then
			Ids[key] = nil
			Keys[id] = nil
		end
	end

	table.clear(Leaving)
	Store.out = true

	-- The dispatch ends here, where the round's wait and each worker's delivery are measured from
	if clocked then
		lap("handIn")
		Clock.dispatched = Clock.from
	end
end

return HandIns
