--[[
    A relay worker's side of each run, in an Actor's VM: the hand-ins read into
    its own world and views, the calls queued for them, and the watches and
    turns of the viewers it is handed, which one result carries back
--]]

--!strict
--!native
local Delivery = require(script.Parent.Turn.Delivery)
local Ports = require(script.Ports)
local Retire = require(script.Parent.Turn.Retire)
local Slots = require(script.Parent.Parent.Slots)
local Store = require(script.Store)
local Turn = require(script.Parent.Turn)
local Types = require(script.Parent.Config.Types.Remote)
local Wire = require(script.Parent.Wire)

local AT: { [string]: number } = Wire.CLOCK_AT -- Each section's offset in the clocks

type Bot = Types.Bot
type Copy = Wire.Copy
type Hand = Wire.Hand
type Key = Types.Key
type Settings = Turn.Settings
type Shared = Wire.Shared
type View = Turn.View
type Viewer = Turn.Viewer

local World: Turn.World = Turn.world
local Changes: boolean = false -- Whether records go as changes, as the settings say

-- Each key's handle by its id, which Turn keeps the key's view under, and each handle's id
local Handles: { [number]: Key } = {}
local Ids: { [Key]: number } = Store.ids
local Nobody: Bot = { Name = "" } -- What a viewer table holds before its first viewer is read into it

-- What this worker last told the front of each view it ran, by its handle, the copy the front keeps of it
local Shadows: { [Key]: Copy } = {}

-- The handles a removal let go this run, kept through the run's sweep so one handed in again keeps the watcher bits
-- its targets' views hold for it, as the front's own Turn keeps them by key
local Leaving: { [Key]: boolean } = {}

local Header: Shared = Store.header -- The shared hand-in's header, bands and marks
local Places: buffer = Store.places -- u16 by slot: its place from 1 in this run's walk
local Observed: { [Key]: boolean } = Store.observed -- The handles whose blocks a sink observes

-- The viewers handed in, each hand and viewer table kept for its place in the list and reused run to run
local Hands: { Hand } = Store.hands
local Pool: { Viewer } = {}
local List: { Viewer } = Store.list

local Writer: Wire.Writer = Store.writer
local take: (index: number) -> () = Ports.take

-- Turn's running totals as the last result counted them
local Sent: number = 0
local Cut: number = 0
local Visited: number = 0
local Rest: number = 0

-- With relay.clocks on, each run's clocks, laid out as Wire.CLOCKS names them and made at setup, and when the part of
-- the run being timed began
local Clock: { on: boolean, laps: buffer, from: number } = { on = false, laps = buffer.create(0), from = 0 }

local Remote = {}

-- The handle Turn keeps an id's view under, made the first time the id is handed in
local function handle(id: number): Key
	local kept: Key? = Handles[id]
	if kept then
		return kept
	end

	local made: Bot = { Name = `{id}` }
	Handles[id] = made
	Ids[made] = id

	return made
end

-- Forgets a removed viewer's handle, so an id handed in after it makes a new one
local function forget(id: number)
	local kept: Key? = Handles[id]
	if kept then
		Handles[id] = nil
		Ids[kept] = nil
		Shadows[kept] = nil
	end
end

-- The viewer table kept for a place in the list, made the first time the list is that long
local function viewerAt(index: number): Viewer
	local kept: Viewer? = Pool[index]
	if kept then
		return kept
	end

	local made: Viewer = {
		key = Nobody,
		slot = nil,
		position = vector.zero,
		acknowledged = 0,
		received = 0,
		target = nil,
		look = nil,
		zoomed = false,
		delay = 0,
	}
	Pool[index] = made

	return made
end

-- The shadow of what the front holds of a handle's view, made empty the first time the view runs here
local function shadowOf(key: Key): Copy
	local kept: Copy? = Shadows[key]
	if kept then
		return kept
	end

	local made: Copy = Wire.copy()
	Shadows[key] = made

	return made
end

--[[
    Starts Turn in this worker's VM with the settings the front built for
    its own Turn.start, copied across the boundary, and this worker's ports,
    with its clocks while relay.clocks is on
--]]

function Remote.setup(settings: Settings)
	Changes = settings.changes
	Clock.on = settings.clocks == true
	if Clock.on then
		Clock.laps = buffer.create(Wire.CLOCK_BYTES)
	end

	Turn.start(settings, {
		send = Ports.send,
		sendWithheld = Ports.sendWithheld,
		heard = Ports.heard,
		traffic = Ports.traffic,
		isHidden = Ports.isHidden,
		valid = Slots.valid,
		observing = Ports.observing,
		observes = Ports.observes,
		relayed = Ports.relayed,
		withheld = Ports.tapWithheld,
	})
end

-- Writes the seconds since the part of the run being timed began as that part's, and begins the next part
local function lapped(at: number)
	local now: number = os.clock()
	buffer.writef64(Clock.laps, at, now - Clock.from)
	Clock.from = now
end

--[[
    One run on this worker: the looks and Invisible marks set between runs, then
    the calls queued between runs, both as the front's world stood when they
    were made, then the run's bodies, then the viewers handed in, whose watches
    and turns run as the front's serial run of the same list would, the run
    before's footsteps kept for a turn the hand-in marks as following a run its
    viewer was left. A turn that throws is kept with its place and text and ends
    the turns after it here. Gives the run's result, and while relay.clocks is
    on its clocks, a buffer this worker keeps and rewrites every run
--]]

function Remote.run(shared: buffer, own: buffer): (buffer, buffer?)
	local clocked: boolean = Clock.on
	if clocked then
		Clock.from = os.clock()
	end

	Ports.setOwn(own)

	-- The worker's own hand-in carries the window flag beside resend, before this round's explicit reveals
	local measuring: boolean = bit32.btest(buffer.readu8(own, Delivery.FLAGS_AT), Delivery.FLAG)
	if measuring or Delivery.on then
		Delivery.reset(measuring, 0)
	end

	-- A front that lost a result starts its copies again empty, so each view this worker runs from now goes whole
	if Wire.resend(own) then
		table.clear(Shadows)
	end

	-- A turn the hand-in marks as following a run its viewer was left hears the run before's footsteps, judged by that
	-- run's Invisible marks, so they are kept before this run's change them
	local count: number = Wire.readOwn(own, Hands)
	local missed: boolean = false
	for index: number = 1, count do
		if Hands[index].missed then
			missed = true
			Turn.hush()

			break
		end
	end

	local header: Shared = Header
	local at: number = Wire.readLooks(shared, World, header)

	for index: number = 1, Wire.callCount(own) do
		local kind: number, id: number, slot: number, value: number = Wire.readCall(own, index)
		if kind == Wire.REJECT then
			Retire.reject(value)
			continue
		end
		local key: Key = handle(id)

		if kind == Wire.SHOT_NEAR then
			Turn.shotNear(key, slot, value)
		elseif kind == Wire.REVEAL then
			Turn.reveal(key, slot)
		elseif kind == Wire.REVEAL_ALL then
			Turn.revealAll(key, value)
		elseif kind == Wire.SET_DISTANCE then
			Turn.setDistance(key, value)
		elseif kind == Wire.REMOVE then
			Turn.remove(key)
			Shadows[key] = nil
			Leaving[key] = true
		else
			error(`A relay worker's queued call is of kind 1 to 6, not {kind}`)
		end
	end

	if clocked then
		lapped(AT.unpack)
	end

	-- The run before's footsteps are kept while one of this run's turns follows a run its viewer was left, so long as
	-- the world holds them, that run the last Turn filed, which a run that threw before filing never is
	local carry: boolean = missed and Turn.filed() == header.run - 1
	Retire.begin()
	Turn.begin(header.run, header.tick, header.elapsed, header.wire, header.tune, carry)
	Wire.readBodies(shared, at, World, header, Changes)

	local places: number = header.places
	local walk: buffer = World.walk
	for place: number = 1, places do
		buffer.writeu16(Places, buffer.readu16(walk, place * 2) * 2, place)
	end

	if clocked then
		lapped(AT.bodies)
	end

	Turn.file(places)

	if clocked then
		lapped(AT.grid)
	end

	table.clear(Observed)
	for index: number = 1, header.observedCount do
		Observed[handle(header.observed[index])] = true
	end

	Ports.setObserving(header.observing)

	for index: number = 1, count do
		local hand: Hand = Hands[index]
		local viewer: Viewer = viewerAt(index)

		viewer.key = handle(hand.id)
		Leaving[viewer.key] = nil
		viewer.slot = hand.slot
		viewer.position = hand.position
		viewer.acknowledged = hand.acknowledged
		viewer.received = hand.received
		viewer.look = hand.look
		viewer.zoomed = hand.zoomed
		viewer.delay = hand.delay

		local target: number? = hand.target
		if target ~= nil then
			viewer.target = handle(target)
		else
			viewer.target = nil
		end

		List[index] = viewer
	end

	for index: number = count + 1, #List do
		List[index] = nil
	end

	Wire.begin(Writer, places)
	Turn.ready(List)

	-- A handle let go and not handed in again is forgotten once the sweep has taken it off its targets' views
	for key: Key in Leaving do
		local id: number? = Ids[key]
		if id ~= nil then
			forget(id)
		end
	end

	table.clear(Leaving)

	for index: number = 1, count do
		local viewer: Viewer = List[index]
		local target: Key? = viewer.target
		if target ~= nil then
			Wire.watch(Writer, Turn.watch(viewer, target, Hands[index].sequence))
		end
	end

	if clocked then
		lapped(AT.ready)
	end

	local failed: number = 0
	local failure: string = ""
	for index: number = 1, count do
		if List[index].target == nil then
			local ran: boolean, thrown: unknown = pcall(take, index)
			if not ran then
				failed = index
				failure = tostring(thrown)

				break
			end
		end
	end

	if clocked then
		lapped(AT.turns)
	end

	-- Every view due a turn this run, taken or not after a throw, as it now stands against what the front holds
	for index: number = 1, count do
		local viewer: Viewer = List[index]
		if viewer.target == nil then
			local key: Key = viewer.key
			local view: View? = Turn.view(key)
			if view then
				Wire.view(Writer, Hands[index].id, view, shadowOf(key))
			end
		end
	end

	if clocked then
		lapped(AT.views)
	end

	local sent: number, cut: number, visited: number, rest: number = Turn.counts()
	local result: buffer = Wire.finish(Writer, sent - Sent, cut - Cut, visited - Visited, rest - Rest, failed, failure)
	Sent = sent
	Cut = cut
	Visited = visited
	Rest = rest

	if not clocked then
		return result, nil
	end

	-- The turns' parts lead the clocks, as Turn.clocks lays them out
	lapped(AT.pack)
	buffer.copy(Clock.laps, 0, Turn.clocks())

	return result, Clock.laps
end

return Remote
