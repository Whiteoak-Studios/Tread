--[[
    The relay's per-viewer core: every view and what a viewer's turn does to
    it, reading only the world of per-slot facts the front fills each run and
    calling out only through the ports start hands it
--]]

--!strict
--!native
local Calls = require(script.Calls)
local Crowd = require(script.Crowd)
local Entries = require(script.Entries)
local Retire = require(script.Retire)
local Lifecycle = require(script.Lifecycle)
local Math = require(script.Parent.Parent.Parent.Step.Math)
local Merge = require(script.Parent.Parent.Parent.Functions.Merge)
local Pending = require(script.Pending)
local Relevancy = require(script.Relevancy)
local Room = require(script.Room)
local Schedule = require(script.Schedule)
local Store = require(script.Store)
local Types = require(script.Parent.Config.Types.Turn)
local Viewers = require(script.Viewers)
local Withheld = require(script.Withheld)

local MILLISECONDS: number = Math.MILLISECONDS -- A second's

-- Each block keeps the recipients still to acknowledge it as a mask, a bit each: SELF its own viewer
local SELF: number = 2 ^ 0

-- What a viewer holds for a slot, a bit each but the last three, which count the band edges the slot is inside
local RELEVANT: number = 2 ^ 0 -- Inside its relevancy for the slot's kind
local PAST: number = 2 ^ 1 -- The pending reveal is of a player its last run held culled, so it carries its past
local CULLED: number = 2 ^ 2 -- Relevant and hidden by anti-ESP this run, so its steps may be heard
local SENT: number = 2 ^ 3 -- Currently sent: from the tick its reveal is first carried until its hide is
local REVEAL: number = 2 ^ 4 -- A reveal pending
local HIDE: number = 2 ^ 5 -- A hide pending
local VISIBILITY_CARRIED: number = 2 ^ 6 -- The pending reveal or hide has ridden a block since it last changed
local LOOK: number = 2 ^ 7 -- The look pending
local LOOK_CARRIED: number = 2 ^ 8
local HELD: number = 2 ^ 9 -- The held item pending
local HELD_CARRIED: number = 2 ^ 10
local OWN: number = 2 ^ 11 -- The viewer's own character, whose looks it is given and which it is never sent
local EDGES_AT: number = 13 -- The first of the edge count's bits
local EDGES_WIDTH: number = 3 -- Its bits, which count up to Constants.MAX_BANDS less 1 edges
local EDGES: number = (2 ^ EDGES_WIDTH - 1) * 2 ^ EDGES_AT -- All of them, cleared whenever relevancy is
local LOOKS: number = LOOK + LOOK_CARRIED + HELD + HELD_CARRIED

-- What a watched target's withheld block holds for a slot, a bit each
local WITHHELD: number = 2 ^ 0 -- A culled player the target is not sent, which its watchers get

type Clock = Types.Clock
type Key = Types.Key
type Lists = Types.Lists
type Past = Types.Past
type Ports = Types.Ports

-- The types callers name through Turn, which its types file holds
export type Viewer = Types.Viewer
export type OutOfView = Types.OutOfView
export type Settings = Types.Settings
export type Tuning = Types.Tuning
export type Steps = Types.Steps
export type World = Types.World
export type Withheld = Types.Withheld
export type View = Types.View

local KIND_CODES: { [string]: number } = Store.KIND_CODES
local LAP: { [string]: number } = Store.LAP
local World: World = Store.world
local Present: buffer = World.present
local Generations: buffer = World.generations
local Facings: buffer = World.facings
local Steps: Steps = Store.steps
local Past: Past = Store.past
local Clock: Clock = Store.clock
local Lists: Lists = Store.lists
local Views: { [Key]: View } = Store.views
local Ports: Ports = Store.ports

local acknowledge: (view: View, newest: number, mask: number, bit: number) -> () = Pending.acknowledge
local lookAgain: (view: View, slot: number, flags: number) -> number = Pending.lookAgain
local renumber: (view: View, latest: number) -> () = Pending.renumber
local restyle: (view: View, slot: number, flags: number) -> number = Pending.restyle
local track: (view: View, slot: number) -> () = Pending.track
local address: (view: View) -> () = Viewers.address
local viewOf: (key: Key) -> View = Viewers.viewOf
local consider: (view: View, viewer: Viewer, own: number?) -> () = Relevancy.consider
local lapped: (part: number) -> () = Relevancy.lapped
local schedule: (
	view: View,
	own: number?,
	origin: vector,
	looking: vector?,
	zoomed: boolean,
	missed: number
) -> (number, number, number, number, number, number) =
	Schedule.schedule
local addHide: (view: View, slot: number) -> () = Entries.addHide
local addReveal: (view: View, slot: number) -> () = Entries.addReveal
local listen: (view: View, origin: vector, first: number, last: number) -> () = Entries.listen
local addLook: (view: View, slot: number) -> () = Withheld.addLook
local withhold: (view: View) -> () = Withheld.withhold
local placeRecords: (view: View, list: { number }, count: number, budget: number) -> () = Room.placeRecords
local flush: () -> () = Room.flush

-- The world the front fills, and the codes and flags it fills the world and reads a view by
local Turn = {
	world = World,
	KIND_CODES = KIND_CODES,
	SENT = SENT,
	OWN = OWN,
	WITHHELD = WITHHELD,
}

-- The viewer's own character: no reveal or record, and a look entry when it is made and on each change
local function claim(view: View, own: number?)
	local previous: number? = view.own
	if previous ~= nil and previous ~= own then
		local flags: number = buffer.readu16(view.flags, previous * 2)
		buffer.writeu16(view.flags, previous * 2, bit32.band(flags, bit32.bnot(OWN + LOOKS)))
	end

	view.own = own

	if own == nil or buffer.readu32(Present, own * 4) ~= Store.run then
		return
	end

	local flags: number = bit32.band(buffer.readu16(view.flags, own * 2), bit32.bnot(RELEVANT + EDGES + CULLED))
	flags = bit32.band(flags, bit32.bnot(SENT + REVEAL + HIDE + VISIBILITY_CARRIED + PAST))

	local generation: number = buffer.readu8(Generations, own)
	if bit32.btest(flags, OWN) and buffer.readu8(view.generations, own) == generation then
		flags = restyle(view, own, flags)
	else
		buffer.writeu8(view.generations, own, generation)
		flags = lookAgain(view, own, bit32.bor(flags, OWN))
	end

	track(view, own)
	buffer.writeu16(view.flags, own * 2, flags)
end

--[[
    One viewer's turn: its acknowledgment, its own character, every body
    against it, then its blocks, each copied to its watchers: pending hides,
    reveals and looks, the footsteps it can hear, the records it is owed
    inside the hard budget and the rest inside the soft budget, and last
    the withheld block, to its watchers alone, each part timed into
    Turn.clocks while relay.clocks is on

    @ back | the newest block its client was sent watching, on the run it
    is back from a spectate, nil on any other

    @ missed | whether the relay's budget left the viewer in the run
    before, so each pair's credit counts every relay tick since its last
    turn, held to MOST_CREDIT, and it hears that run's footsteps first
--]]

function Turn.turn(viewer: Viewer, back: number?, missed: boolean?)
	local clocked: boolean = Clock.on
	if clocked then
		Clock.from = os.clock()
	end

	local key: Key = viewer.key
	local view: View = viewOf(key)
	local since: number = 0
	if missed and view.turned ~= 0 then
		since = Store.runTick - view.turned
	end

	view.turned = Store.runTick

	-- Its own radii: players and bodies enter inside its distance in the server's proportion and leave past it, and
	-- sleepers and NPCs go no farther than it either
	local distance: number = view.distance
	Store.enterSquared = (distance * Store.radii.enter / Store.radii.leave) ^ 2
	Store.leaveSquared = distance * distance
	Store.sleeperSquared = math.min(Store.radii.sleepers, distance) ^ 2
	Store.npcRangeSquared = math.min(Store.radii.npcs, distance) ^ 2

	-- A reveal's past reaches back past its client's delay, held to the rewind's range, by one relay tick
	if Past.on then
		local delay: number = math.clamp((viewer.delay or 0) / MILLISECONDS, Past.delayMin, Past.delayMax)
		Past.span = math.ceil(delay * Store.relayRate) + 1
	end

	-- Back from a spectate, its client may acknowledge the target's blocks a while yet, so its own go on past them,
	-- and its records go whole until it acknowledges one of them
	if back ~= nil then
		renumber(view, back)
		view.baseFloor = Store.run
	end

	acknowledge(view, viewer.acknowledged, viewer.received, SELF)
	address(view)
	Store.copied = false

	local own: number? = viewer.slot
	if own ~= nil and not Ports.valid(own) then
		error(`A viewer's slot is one of the slot table's slots, not {own}`)
	end

	claim(view, own)

	if clocked then
		lapped(LAP.head)
	end

	Retire.startView()
	consider(view, viewer, own)

	-- Where the view cone looks while the viewer has a body: its newest look with the out-of-view rate, until its
	-- first one its body's facing, and without the rate always its facing
	local origin: vector = viewer.position
	local looking: vector? = nil
	if own ~= nil and buffer.readu32(Present, own * 4) == Store.run then
		local look: vector? = viewer.look
		if Store.outOfViewRate and look then
			looking = look
		else
			local facing: number = buffer.readf64(Facings, own * 8)
			looking = vector.create(-Math.sin(facing), 0, -Math.cos(facing))
		end
	end

	local hides: number, reveals: number, restyles: number, floors: number, fills: number, rested: number =
		schedule(view, own, origin, looking, viewer.zoomed == true, since)

	if clocked then
		lapped(LAP.schedule)
	end

	-- Its traffic is read the first time it needs room, so a viewer with nothing due makes no read
	Room.reset()

	for index: number = 1, hides do
		addHide(view, Lists.hides[index])
	end

	for index: number = 1, reveals do
		addReveal(view, Lists.reveals[index])
	end

	Retire.unplaced()

	for index: number = 1, restyles do
		addLook(view, Lists.restyles[index])
	end

	-- A culled enemy's steps go once, to each viewer it is culled from inside the step's range, and a turn after a
	-- run its viewer was left hears the steps of that run first, a run late, as it finds the enemies this turn
	if missed then
		listen(view, origin, Steps.count, Steps.count + Steps.carried - 1)
	end

	listen(view, origin, 0, Steps.count - 1)

	placeRecords(view, Lists.floors, floors, Store.hard)
	placeRecords(view, Lists.fills, fills, Store.soft)

	-- The fills of the players outside the crowd cap take only the soft room the others leave
	if rested > 0 then
		placeRecords(view, Lists.rest, rested, Store.soft)
	end

	if clocked then
		lapped(LAP.place)
	end

	flush()

	if view.watcherCount > 0 then
		withhold(view)
	end

	if clocked then
		lapped(LAP.send)
	end
end

-- The view kept for a key, or nil before its first run
function Turn.view(key: Key): View?
	return Views[key]
end

-- Every view, by its key
function Turn.views(): { [Key]: View }
	return Views
end

--[[
    The running totals since start of the records the band ticks placed in
    a viewer's blocks, of those the viewer's room left out, of the bodies
    the viewers' turns gathered to measure, and of the candidates the turns
    held outside their viewer's crowd cap
--]]

function Turn.counts(): (number, number, number, number)
	local sent: number, cut: number = Room.placed()

	return sent, cut, Store.radii.grid.visited, Crowd.rest
end

--[[
    With relay.clocks on, the seconds each part of this run's turns took so
    far, summed over them, an f64 a part: head, gather, measure, settle,
    schedule, place and send, as Wire.CLOCKS names them first. The buffer is
    the core's own, rewritten by each turn and zeroed by each begin
--]]

function Turn.clocks(): buffer
	return Clock.laps
end

-- Every function a part lists is defined with its signature, and every function a file defines is listed
local _: Types.Own, _: Types.Lifecycle, _: Types.Calls = Turn, Lifecycle, Calls
local _: typeof(Turn), _: typeof(Lifecycle), _: typeof(Calls) =
	Turn :: Types.Own, Lifecycle :: Types.Lifecycle, Calls :: Types.Calls

-- Each sibling's functions join the module's table, and a name defined twice stops the load
Merge(Turn, { Lifecycle, Calls }, "Turn")

return Turn :: Types.Turn
