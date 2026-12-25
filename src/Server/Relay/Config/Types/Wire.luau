--[[
    The wire's types: what its callers name through it, and the members
    each of its files defines, one part a file, with the table the module
    returns, their join
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Parent.Parent.Codec.Block)
local Turn = require(script.Parent.Parent.Parent.Turn)

type Tuning = Turn.Tuning
type View = Turn.View
type World = Turn.World

-- What the shared hand-in carries beside the world's own facts, which the front fills and a worker reads back
export type Shared = {
	run: number,
	tick: number, -- Unwrapped
	elapsed: number,
	wire: number,
	tune: Tuning, -- The run's bands, the front's own as it writes them, and a reader's lists reused run to run
	places: number, -- The bodies the front's walk filed this run, the places of world.walk from 1
	looks: { number }, -- The slots whose look or Invisible changed since the last run, for lookCount
	lookCount: number,
	helds: { number }, -- And those whose held item this run's walk changed, for heldCount
	heldCount: number,
	observing: boolean, -- Whether any sink observes anything
	observed: { number }, -- The ids of the keys a sink observes the blocks of, for observedCount
	observedCount: number,
	kinds: buffer, -- u8 by slot: anti-ESP's kind for each, as AntiEsp.answers gives it, read for present slots
	teams: buffer, -- f64 by slot: and its team, NaN for none
}

-- The calls queued for one worker's views, in call order, which the front empties once a hand-in carries them
export type Calls = {
	data: buffer,
	count: number,
}

-- One viewer as a worker is handed it, beside its Turn.Viewer's own fields
export type Hand = {
	id: number,
	slot: number?,
	target: number?, -- The id of the viewer it spectates
	position: vector,
	look: vector?,
	acknowledged: number,
	received: number,
	sequence: number, -- latest for a watcher, the back of a viewer back from a spectate, 0 otherwise
	back: boolean, -- Whether a viewer with no target is back from a spectate this run, its back in sequence
	zoomed: boolean, -- Whether its players go at the nearest band's rates wherever they stand
	missed: boolean, -- Whether the relay's budget left a viewer with no target in the run before
	traffic: number, -- Volt's count read at dispatch, for a viewer with no target
	team: number, -- Anti-ESP's team for its own slot, NaN for none
	row: number, -- Its visible row's offset in the buffer holding it: the export's when written, where its quiet row
	-- has the same offset in the quiet buffer, and the hand-in's when read, its quiet row ROW_BYTES past it
	delay: number, -- Its client's interpolation delay in milliseconds, 0 to 255, which its reveals' past reaches past
}

-- A copy of a view's withheld set
export type Withheld = {
	flags: buffer, -- u8 by slot: Turn.WITHHELD for a slot withheld from it
	lives: buffer, -- u8 by slot: the life a withheld slot's stretch belongs to
}

-- What the front keeps of a view a worker hosts: what isSent, viewersOf and keyframe read of it
export type Copy = {
	own: number?,
	tracked: { number }, -- In the view's own order
	flags: buffer, -- u16 by slot: Turn.SENT and Turn.OWN as the view holds them
	generations: buffer, -- u8 by slot: the life of a slot sent or of its own, 0 for any other
	kinds: buffer, -- u8 by slot: the kind code a slot sent was revealed as, 0 for any other
	withheld: Withheld?, -- Made the first time the view is watched
}

-- A worker's result being written, its buffer kept across runs
export type Writer = {
	data: buffer,
	at: number,
	places: number, -- This run's walk places, which each turn's rows of asks and marks hold a bit for
	rowBytes: number,
	turns: number,
	section: number, -- Where the turn being written starts
	asks: number, -- Where its row of asks starts
	marks: number, -- And its row of marks, the asks the front hands anti-ESP as only stamping their pairs
	events: number, -- Where its count of events is
	views: number,
	viewsStart: number, -- Where the first view's changes start
	answers: buffer, -- Each watcher's answer, in list order
	answerCount: number,
}

-- A worker's result being read by the front, each turn and view in order
export type Reader = {
	data: buffer,
	turns: number,
	views: number,
	answers: number,
	places: number,
	sent: number, -- The records the band ticks placed, those cut, the bodies gathered and the candidates held outside a
	-- crowd cap, this run
	cut: number,
	visited: number,
	rest: number,
	failed: number, -- The place from 1 in the worker's list of the viewer whose turn threw, 0 for none
	failure: string, -- And its error's text
	place: number, -- The place from 1 in the worker's list of the viewer whose turn was read last
	recipients: { number }, -- Its recipients' ids, the viewer first, then each watcher by bit
	recipientCount: number,
	block: buffer, -- The bytes of the newest block or withheld block read, valid until the next event
	sequence: number, -- The newest heard sequence read
	tap: Block.Block, -- The newest tap's records, each at its slot's record in the front's own records
	_at: number, -- Where the next turn starts
	_turn: number, -- The turns read
	_asks: number,
	_marks: number,
	_event: number,
	_left: number, -- The events of the turn still to read
	_view: number, -- The views read
	_viewAt: number,
	_viewEnd: number,
	_answersAt: number,
}

-- The constants callers read on the wire's table, and the members Wire/init.luau defines
export type Own = {
	ROW_BYTES: number,
	SHOT_NEAR: number,
	REVEAL: number,
	REVEAL_ALL: number,
	SET_DISTANCE: number,
	REMOVE: number,
	REJECT: number,
	SEND: number,
	RELAYED: number,
	HEARD: number,
	WITHHELD: number,
	WITHHELD_TAP: number,
	CLOCKS: { string },
	CLOCK_AT: { [string]: number },
	CLOCK_BYTES: number,
	tuning: () -> Tuning,
}

-- The members Wire/HandIn.luau defines
export type HandIn = {
	writeShared: (world: World, shared: Shared) -> buffer,
	calls: () -> Calls,
	call: (calls: Calls, kind: number, id: number, slot: number, value: number) -> (),
	writeOwn: (
		calls: Calls,
		hands: { Hand },
		count: number,
		visible: buffer,
		quiet: buffer,
		resend: boolean
	) -> buffer,
}

-- The members Wire/Unpack.luau defines
export type Unpack = {
	readLooks: (data: buffer, world: World, into: Shared) -> number,
	readBodies: (data: buffer, at: number, world: World, into: Shared, changes: boolean) -> (),
	callCount: (data: buffer) -> number,
	resend: (data: buffer) -> boolean,
	readCall: (data: buffer, index: number) -> (number, number, number, number),
	readOwn: (data: buffer, hands: { Hand }) -> number,
}

-- The members Wire/Result.luau defines
export type Result = {
	writer: () -> Writer,
	begin: (writer: Writer, places: number) -> (),
	watch: (writer: Writer, watched: boolean?) -> (),
	turn: (writer: Writer, place: number, ids: { number }, count: number) -> (),
	ask: (writer: Writer, place: number) -> (),
	mark: (writer: Writer, place: number) -> (),
	send: (writer: Writer, block: buffer) -> (),
	relayed: (writer: Writer, block: Block.Block, bytes: buffer?) -> (),
	heard: (writer: Writer, sequence: number) -> (),
	withheld: (writer: Writer, block: buffer) -> (),
	withheldTap: (writer: Writer, block: Block.Block) -> (),
	finish: (
		writer: Writer,
		sent: number,
		cut: number,
		visited: number,
		rest: number,
		failed: number,
		failure: string
	) -> buffer,
}

-- The members Wire/Copies.luau defines
export type Copies = {
	copy: () -> Copy,
	view: (writer: Writer, id: number, view: View, shadow: Copy) -> (),
	applyView: (reader: Reader, copy: Copy) -> (),
}

-- The members Wire/Collect.luau defines
export type Collect = {
	reader: (records: buffer) -> Reader,
	open: (reader: Reader, data: buffer) -> (),
	watched: (reader: Reader, index: number) -> boolean?,
	nextTurn: (reader: Reader) -> boolean,
	asks: (reader: Reader, places: { number }) -> number,
	marks: (reader: Reader, places: { number }) -> number,
	nextEvent: (reader: Reader) -> number,
	nextView: (reader: Reader) -> number,
}

export type Wire = {
	ROW_BYTES: index<Own, "ROW_BYTES">,
	SHOT_NEAR: index<Own, "SHOT_NEAR">,
	REVEAL: index<Own, "REVEAL">,
	REVEAL_ALL: index<Own, "REVEAL_ALL">,
	SET_DISTANCE: index<Own, "SET_DISTANCE">,
	REMOVE: index<Own, "REMOVE">,
	REJECT: index<Own, "REJECT">,
	SEND: index<Own, "SEND">,
	RELAYED: index<Own, "RELAYED">,
	HEARD: index<Own, "HEARD">,
	WITHHELD: index<Own, "WITHHELD">,
	WITHHELD_TAP: index<Own, "WITHHELD_TAP">,
	CLOCKS: index<Own, "CLOCKS">,
	CLOCK_AT: index<Own, "CLOCK_AT">,
	CLOCK_BYTES: index<Own, "CLOCK_BYTES">,
	tuning: index<Own, "tuning">,
	writeShared: index<HandIn, "writeShared">,
	calls: index<HandIn, "calls">,
	call: index<HandIn, "call">,
	writeOwn: index<HandIn, "writeOwn">,
	readLooks: index<Unpack, "readLooks">,
	readBodies: index<Unpack, "readBodies">,
	callCount: index<Unpack, "callCount">,
	resend: index<Unpack, "resend">,
	readCall: index<Unpack, "readCall">,
	readOwn: index<Unpack, "readOwn">,
	writer: index<Result, "writer">,
	begin: index<Result, "begin">,
	watch: index<Result, "watch">,
	turn: index<Result, "turn">,
	ask: index<Result, "ask">,
	mark: index<Result, "mark">,
	send: index<Result, "send">,
	relayed: index<Result, "relayed">,
	heard: index<Result, "heard">,
	withheld: index<Result, "withheld">,
	withheldTap: index<Result, "withheldTap">,
	finish: index<Result, "finish">,
	copy: index<Copies, "copy">,
	view: index<Copies, "view">,
	applyView: index<Copies, "applyView">,
	reader: index<Collect, "reader">,
	open: index<Collect, "open">,
	watched: index<Collect, "watched">,
	nextTurn: index<Collect, "nextTurn">,
	asks: index<Collect, "asks">,
	marks: index<Collect, "marks">,
	nextEvent: index<Collect, "nextEvent">,
	nextView: index<Collect, "nextView">,
}

return {}
