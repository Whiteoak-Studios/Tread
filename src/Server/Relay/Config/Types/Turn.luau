--[[
    Turn's types: the viewer, settings, bands, ports, world and view its
    callers name through it, the state its files share, and the members each
    of its files defines, one part a file, with the table it returns, their join
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Parent.Parent.Codec.Block)

type Bot = { Name: string }

-- A player or one of Volt's bots, the handle a turn keeps a view under
export type Key = Player | Bot

-- One viewer as the front hands it to a turn, the server handle's own table
export type Viewer = {
	key: Key, -- The player or bot, a handle a turn keeps its view under and hands the ports, never reading it
	slot: number?, -- Its own character's slot, nil while it has none
	position: vector, -- Where its relevancy, bands and earshot are measured from
	acknowledged: number, -- The newest relay sequence its client received, 0 for none
	received: number, -- The mask of the 16 sequences before that one, bit 0 the one just before
	target: Key?, -- The viewer it spectates, whose blocks it gets copies of in place of its own; nil for none
	look: vector?, -- The newest look its client sent, a unit vector on the ground; nil before any
	zoomed: boolean?, -- Whether its players go at the nearest band's rates wherever they stand; nil as false
	delay: number?, -- The interpolation delay in milliseconds its client's newest Move gave, 0 to 255; nil as 0
}

-- The out-of-view rate as a turn reads it: the rate, the radius squared, and the cone's half-angle as its cosine
-- squared, with whether it is wider than a quarter turn
export type OutOfView = {
	rate: number,
	radiusSquared: number,
	cosineSquared: number,
	wide: boolean,
}

-- The game's settings as a turn reads them, worked out by the front once at start: the radii each viewer's own
-- render distance caps in studs, the rest of each distance squared, each rate in hertz and each budget in bytes a
-- second. The bands come with each run, in a Tuning
export type Settings = {
	relayRate: number,
	enter: number, -- relevancy.enter
	leave: number, -- relevancy.leave
	sleepers: number, -- sleepers.radius
	npcs: number, -- npcs.range
	weightNear: number,
	weightFar: number,
	weightShooter: number,
	weightCone: number,
	shotRate: number,
	soft: number,
	hard: number,
	npcNearSquared: number,
	npcFarRate: number,
	earshot: { number }, -- Each footstep kind's squared range by its code, negative for a kind the game gives none
	outOfView: OutOfView?, -- Nil while the game gives none, so no player is held to it
	changes: boolean, -- Whether records go as changes
	clocks: boolean, -- Whether each turn times its parts, as relay.clocks says
	past: boolean, -- Whether a reveal of a player anti-ESP had hidden carries its past, as relay.past says
	delayMin: number, -- rewind.delayMin and delayMax in seconds, which a viewer's delay is held to for its past
	delayMax: number,
}

-- The distance bands as a run's turns read them, which the front works out from tiers.bands and tiers.edges and hands
-- in each run: the band count, the crowd cap's flags, size, rate and floor, all 0 while there is none, each band's aim
-- and floor in hertz, nearest first, and each edge's enter and leave in studs squared, the nearest first
export type Tuning = {
	bands: number,
	flags: number,
	crowdSize: number,
	crowdRate: number,
	crowdFloor: number,
	aims: { number },
	floors: { number },
	enters: { number },
	leaves: { number },
}

-- Everything a turn calls outside itself, handed in once at start
export type Ports = {
	send: (keys: { Key }, data: buffer) -> (), -- One block to a viewer and the moderators watching it
	sendWithheld: (keys: { Key }, data: buffer) -> (), -- One withheld block to those moderators
	heard: (keys: { Key }, count: number, sequence: number) -> (), -- The first count keys were sent that block
	traffic: (key: Key) -> number, -- Volt's count of the bytes sent to a viewer over the last second
	isHidden: (viewer: Viewer, slot: number) -> boolean, -- Anti-ESP's answer for a pair
	valid: (slot: number) -> boolean, -- Whether a value is one of the slot table's slots
	observing: () -> boolean, -- Whether a sink observes any viewer's blocks or withheld records
	observes: (keys: { Key }, count: number) -> boolean, -- Whether a sink observes any of the first count keys
	relayed: (keys: { Key }, count: number, block: Block.Block, data: buffer) -> (), -- The taps' copy of a block
	withheld: (target: Key, block: Block.Block, data: buffer) -> (), -- And of a withheld block
}

-- This run's footsteps: whose each is, its kind, where it fell, and its entry, encoded once for every viewer. Past the
-- count, carried more of the run before's, kept for a turn that follows a run its viewer was left
export type Steps = {
	count: number,
	carried: number,
	capacity: number, -- The steps the buffers hold before they grow
	slots: buffer, -- u16
	kinds: buffer, -- u8: its kind's code from 1
	places: { vector }, -- By step from 1
	data: buffer, -- Its entry
}

-- Each slot's facts as every turn reads them, which the front fills each run, by slot in buffers, and the looks and
-- held items the front sets between runs
export type World = {
	present: buffer, -- u32: the last run it was handed in with an entry
	since: buffer, -- u32: the first run of its streak of runs handed in one after another with this life and kind
	generations: buffer, -- u8: its life
	kinds: buffer, -- u8: its kind's code
	unparked: buffer, -- u32: the last run it was in the states and not Parked
	facings: buffer, -- f64: its body's facing this run
	positions: { vector }, -- By slot plus 1: where it stood this run
	walk: buffer, -- u16 by place from 1: the slot at it in this run's walk of the states
	records: buffer, -- Its record encoded this run
	changed: buffer, -- u32: the relay tick its record last changed, unwrapped
	history: buffer, -- Every slot's record over the last DEPTH runs while records go as changes, a plane a run
	looks: buffer, -- Its look, packed
	lookLengths: buffer, -- u8
	lookVersions: buffer, -- u16: moving on with each change
	lookLives: buffer, -- u8: the generation plus 1 its look was set for, 0 for none
	helds: buffer, -- Its held item, packed
	heldLengths: buffer, -- u8: 0 while nothing is held
	heldVersions: buffer, -- u16
	invisible: buffer, -- u8: the generation plus 1 it is invisible for, 0 for none
	steps: Steps,
}

-- One kind's bodies this run: a list of slots for each square cell of the play area, row by row, each in the order the
-- states were walked, and the cells the turn whose view it is reaches
export type Cells = {
	radius: number, -- The farthest the kind is relevant, which a view's distance caps
	size: number, -- A cell's side in studs
	across: number, -- The cells along each side
	heads: buffer, -- u16 by cell: its list's first slot plus 1, 0 for none
	tails: buffer, -- u16 by cell: its list's last slot
	westmost: number, -- The lowest column holding a body this run, across while none does
	eastmost: number, -- The highest, -1 while none does
	southmost: number, -- And the same for the rows
	northmost: number,
	west: number, -- The lowest column the turn reaches, held to the kind's own, so a kind with no body reaches none
	east: number,
	south: number, -- And the same for the rows
	north: number,
}

-- Where this run's bodies stand: each kind's in cells of its own, so a viewer's turn visits the cells each kind's reach
-- spans in place of every body
export type Grid = {
	cells: { Cells }, -- Each kind's, by its code plus 1, made at start
	following: buffer, -- u16 by slot: the next slot in its cell's list plus 1, 0 at the end
	columns: buffer, -- u16 by slot: its cell's column this run, in its kind's cells
	rows: buffer, -- u16 by slot: and its row
	orders: buffer, -- u16 by slot: its place from 1 in this run's walk of the states
	walk: buffer, -- u16 by place: the slot at it
	positions: { vector }, -- By slot plus 1: where it stood this run
	count: number, -- The bodies this run filed
	visits: { number }, -- A turn's slots to visit, each as its place times SLOTS plus the slot
	visited: number, -- The bodies the turns have gathered since start
}

-- What a watched target's withheld block keeps for each slot, by slot in buffers
export type Withheld = {
	flags: buffer, -- u8
	lives: buffer, -- u8: the generation its withheld stretch belongs to
	lookSent: buffer, -- u16: the look version the watchers were last given
	heldSent: buffer,
	lookFrom: buffer, -- u16: the copy the pending look first rode beside since it last changed
	heldFrom: buffer,
	aim: buffer, -- f32: the band ticks it is owed at its band's aim rate
}

-- What the relay keeps for one viewer: the slots it holds anything for, each field a buffer by slot, the blocks
-- its acknowledgment can still name with the pending entries each carried, and the moderators watching it
export type View = {
	key: Key,
	distance: number, -- Its client's render distance held to relevancy.leave, which is what it has until one comes
	sequence: number, -- The message sequence its next block takes
	newest: number, -- The sequence of the last block it was sent, 0 before the first
	turn: number, -- The last run it was handed in with no target, so its own view ran
	turned: number, -- The relay tick, unwrapped, its own last turn ran on, 0 before the first
	own: number?, -- Its own character's slot when it last ran
	tracked: { number },
	places: buffer, -- u16: each tracked slot's place in tracked, 0 for none
	flags: buffer, -- u16
	generations: buffer, -- u8: the life its stretch, or its own look, belongs to
	kinds: buffer, -- u8: the kind code its reveal carries
	visibilityFrom: buffer, -- u16: the first block the pending reveal or hide rode since it last changed
	lookFrom: buffer, -- u16: the same for each part of a look
	heldFrom: buffer,
	lookSent: buffer, -- u16: the look version it was last given
	heldSent: buffer,
	repeats: buffer, -- u8: the rest repeats left
	lastRecord: buffer, -- u32: the relay tick its last record went in, unwrapped, 0 for none
	shotUntil: buffer, -- u32: the last relay tick a shot near it raises that shooter's rate
	aim: buffer, -- f32: the band ticks it is owed at the target's aim rate
	floor: buffer, -- f32: and at its floor rate
	baseRuns: buffer, -- u32: the newest run whose record every recipient acknowledged, 0 for none; empty unless changes
	baseFloor: number, -- The first run whose blocks may give a baseline, so one acknowledged before it is never used
	ringSequences: buffer, -- u32: each remembered block's sequence plus 1, 0 for none
	ringRuns: buffer, -- u32: the run it went in
	ringStarts: buffer, -- f64: where its entries start in the log
	ringCounts: buffer, -- u16: how many it carried
	ringOwed: buffer, -- u32: the mask of its recipients still to acknowledge it
	log: buffer, -- u16 a pending entry
	logHead: number, -- The entries ever logged
	watchers: { [number]: Key }, -- The moderators watching it, by their bit
	bits: { [Key]: number },
	watcherRuns: buffer, -- u32: the last run each bit's watcher was handed in watching it
	watcherCount: number,
	withheld: Withheld?, -- Its withheld block's state, made the first time it is watched
}

-- The radii each viewer's own render distance caps, in studs, and the grid that finds the bodies inside them
export type Radii = { enter: number, leave: number, sleepers: number, npcs: number, grid: Grid }

-- With relay.clocks on, the seconds each part of this run's turns took, summed over the turns, an f64 a part by its
-- place in LAP, and when the part being timed began
export type Clock = { on: boolean, laps: buffer, from: number }

-- The run before's footsteps, kept by begin while a turn this run follows a run its viewer was left, for file to put
-- past this run's: each that fell while its slot's life was not Invisible, with that life and its kind. Beside them,
-- the Invisible marks as the run hush kept them for had them
export type Carry = {
	count: number,
	capacity: number, -- The steps the buffers hold before they grow
	slots: buffer, -- u16
	kinds: buffer, -- u8: its kind's code from 1
	lives: buffer, -- u8: its slot's generation in the run it fell in
	bodies: buffer, -- u8: and its slot's kind code then
	places: { vector },
	data: buffer,
	marks: buffer, -- u8 by slot
	hushed: number, -- The run whose marks those are, 0 for none
	filed: number, -- The run file last filed, whose footsteps the world's buffers hold, 0 for none
}

-- Records as changes, on while the game's relay.changes is: the run and wire tick each of the history's planes holds,
-- and this run's changes, each encoded once by slot and base for every view sharing that baseline, their buffers made
-- at start while it is on. Beside them, the base each record listed this turn goes against, 0 for whole, and the block
-- the taps are handed with every change expanded
export type Deltas = {
	on: boolean,
	runs: buffer, -- u32
	ticks: buffer, -- u16
	encoded: buffer, -- A record's bytes for each, by slot then base
	stamps: buffer, -- u32: the run each was encoded on, 0 for none
	lengths: buffer, -- u8: its bytes, 0 when its record must go whole
	bases: buffer, -- u8: by slot
	tapped: Block.Block,
}

-- With relay.past on, what a reveal's past reads: whether it is on, rewind's range in seconds, and the relay ticks
-- back the viewer whose turn it is needs, from its delay held to that range. Beside them, the open block's past
-- entries and the bytes they fill
export type Past = { on: boolean, delayMin: number, delayMax: number, span: number, data: buffer, filled: number }

-- The viewer's turn's lists, kept across turns, and each listed record's place in the queue, highest first
export type Lists = {
	hides: { number },
	reveals: { number },
	restyles: { number },
	floors: { number },
	fills: { number },
	rest: { number }, -- The fills of the players outside the viewer's crowd cap, placed after every other
	priorities: buffer, -- f64 by slot
}

-- The world the front fills, the codes and flags it fills the world and reads a view by, and the members
-- Turn/init.luau defines
export type Own = {
	world: World,
	KIND_CODES: { [string]: number },
	SENT: number,
	OWN: number,
	WITHHELD: number,
	turn: (viewer: Viewer, back: number?, missed: boolean?) -> (),
	view: (key: Key) -> View?,
	views: () -> { [Key]: View },
	counts: () -> (number, number, number, number),
	clocks: () -> buffer,
}

-- The members Turn/Lifecycle.luau defines, each run's lifecycle
export type Lifecycle = {
	start: (settings: Settings, ports: Ports) -> (),
	room: (count: number) -> (),
	hush: () -> (),
	begin: (run: number, tick: number, elapsed: number, wire: number, tuning: Tuning, carry: boolean?) -> (),
	file: (count: number) -> (),
	filed: () -> number,
}

-- The members Turn/Calls.luau defines, the front's calls on the views between turns
export type Calls = {
	ready: (viewers: { Viewer }) -> (),
	watch: (viewer: Viewer, target: Key, latest: number) -> boolean?,
	shotNear: (key: Key, slot: number, through: number) -> (),
	reveal: (key: Key, slot: number) -> (),
	revealAll: (key: Key, floor: number) -> (),
	setDistance: (key: Key, distance: number) -> (),
	remove: (key: Key) -> (),
}

export type Turn = {
	world: index<Own, "world">,
	KIND_CODES: index<Own, "KIND_CODES">,
	SENT: index<Own, "SENT">,
	OWN: index<Own, "OWN">,
	WITHHELD: index<Own, "WITHHELD">,
	turn: index<Own, "turn">,
	view: index<Own, "view">,
	views: index<Own, "views">,
	counts: index<Own, "counts">,
	clocks: index<Own, "clocks">,
	start: index<Lifecycle, "start">,
	room: index<Lifecycle, "room">,
	hush: index<Lifecycle, "hush">,
	begin: index<Lifecycle, "begin">,
	file: index<Lifecycle, "file">,
	filed: index<Lifecycle, "filed">,
	ready: index<Calls, "ready">,
	watch: index<Calls, "watch">,
	shotNear: index<Calls, "shotNear">,
	reveal: index<Calls, "reveal">,
	revealAll: index<Calls, "revealAll">,
	setDistance: index<Calls, "setDistance">,
	remove: index<Calls, "remove">,
}

return {}
