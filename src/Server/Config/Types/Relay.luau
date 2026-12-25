--[[
    The relay front's types: the settings, viewer and clock ring its callers
    name through it, the state its files share, and the members each of its
    files defines, one part a file, with the table it returns, their join
--]]

--!strict
--!native
local Config = require(script.Parent.Parent.Parent.Parent.Config)
local Fields = require(script.Parent.Parent.Parent.Parent.Codec.Fields)
local Keyframe = require(script.Parent.Parent.Parent.Parent.Codec.Keyframe)
local State = require(script.Parent.Parent.Parent.Parent.Step.State)
local TurnTypes = require(script.Parent.Parent.Parent.Relay.Config.Types.Turn)
local WireTypes = require(script.Parent.Parent.Parent.Relay.Config.Types.Wire)

type Band = Config.Band
type Command = State.Command
type Crowd = Config.Crowd
type Edge = Config.Edge
type Hand = WireTypes.Hand
type Layout = Fields.Layout
type Reader = WireTypes.Reader
type ServerSettings = Config.ServerSettings
type Shared = Config.Shared
type State = State.State
type Tuning = TurnTypes.Tuning
type UnderLoad = Config.UnderLoad
type Values = State.Values

type Bot = { Name: string }

-- A player or one of Volt's bots, which the relay keeps a view under
export type Key = Player | Bot

export type Platforms = { [number]: vector } -- Each platform's place at the tick, by its id

-- What the server handle starts the relay with: the game's checked tables, its compiled declarations, and the clock
-- the frame caps read, os.clock when left out
export type Settings = {
	shared: Shared,
	server: ServerSettings,
	layout: Layout,
	clock: (() -> number)?,
}

-- One viewer as the server handle hands it in each relay tick, a table it keeps and refills
export type Viewer = {
	key: Key, -- The player or bot, which the relay keeps its view under and hands send and traffic
	slot: number?, -- Its own character's slot, nil while it has none
	position: vector, -- Where its relevancy, bands and earshot are measured from
	acknowledged: number, -- The newest relay sequence its client received, 0 for none
	received: number, -- The mask of the 16 sequences before that one, bit 0 the one just before
	target: Key?, -- The viewer it spectates, whose blocks it gets copies of in place of its own; nil for none
	look: vector?, -- The newest look its client sent, a unit vector on the ground; nil before any
	zoomed: boolean?, -- Whether its players go at the nearest band's rates wherever they stand; nil as false
	delay: number?, -- The interpolation delay in milliseconds its client's newest Move gave, 0 to 255; nil as 0
}

-- Anti-ESP's port that takes a viewer the relay's budget left, with the slots its view tracks and their count
export type Passed = (viewer: Viewer, slots: { number }, count: number) -> ()

-- One section of the relay's clocks over its last WINDOW_SECONDS of runs, a run's seconds each, which stats reads
export type ClockRing = {
	times: { number }, -- Made at its full size
	held: number, -- The runs it holds, up to its size, the first that many of times
	head: number, -- The index the next run goes at
	last: number, -- The newest run's, 0 before the first
}

-- Anti-ESP's answers for a run's viewers, as AntiEsp.answers lays them out: each slot's kind and team, and two rows of
-- bits a viewer by its place in the list, visible and quiet
export type Answers = {
	kinds: buffer,
	teams: buffer,
	visible: buffer,
	quiet: buffer,
}

-- What the queries read of a view: the in-process Turn's own, or the front's copy of one a worker hosts
export type Seen = {
	read own: number?,
	read tracked: { number },
	read flags: buffer,
	read generations: buffer,
	read kinds: buffer,
	read withheld: { read flags: buffer, read lives: buffer }?,
}

-- What a keyframe reads that each run's walk writes: the world's own, or, while a round is out, as the run before
-- left it, which the copies are as of
export type Facts = {
	tick: number, -- The relay tick the run's blocks carry, a u16
	records: buffer,
	helds: buffer,
	heldLengths: buffer,
	generations: buffer,
}

-- One Actor worker as the front keeps it between runs
export type Worker = {
	views: number, -- The views made on it, which a new view's home is picked by
	list: { Viewer }, -- This run's viewers handed to it, in the run's order
	places: { number }, -- Each one's place from 1 in the run's viewers
	count: number,
	watchers: number, -- How many of them watch a target
	hands: { Hand }, -- Each one as its own hand-in carries it, the tables kept run to run
	own: buffer, -- This run's own hand-in, written before any worker is sent its round
	calls: WireTypes.Calls, -- The calls queued for its views since its last hand-in
	reader: Reader,
	round: number, -- The round it was sent this run, 0 for none
	failure: string?, -- What its run threw, once that round landed with no result
	resend: boolean, -- Whether its next hand-in has it send each view it runs whole
	sent: number, -- The last run it was sent, 0 for none
}

-- The ports start hands in, which the front calls itself for the turns its workers took
export type Ports = {
	send: (keys: { Key }, data: buffer) -> (),
	sendWithheld: (keys: { Key }, data: buffer) -> (),
	traffic: (key: Key) -> number,
	isHidden: (viewer: Viewer, slot: number) -> boolean,
	answersOf: (viewers: { Viewer }) -> Answers,
	asked: (viewer: Viewer, slots: { number }, count: number) -> (),
}

-- What the keyframes take from start: the declarations' hash, and the shared table's gravity
export type Keyed = { hash: number, gravity: number }

-- The distance bands and their edges as given, the crowd cap, and the bands every turn reads
export type Bands = { given: { Band }, edges: { Edge }, crowd: Crowd?, tuning: Tuning }

-- Each viewer's homes, places, target and watch by its place in the run's list
export type Dispatch = {
	homes: { number },
	places: { number },
	watched: { Key | false },
	targets: { number },
	ordinals: { number },
	starting: { boolean },
	returning: { boolean },
}

-- The workers' running totals of the records placed and cut, the bodies gathered and the candidates held outside a
-- crowd cap
export type Totals = { sent: number, cut: number, visited: number, rest: number }

-- The frame caps the relay keeps, with what the run being taken left and measured under the budget it began with
export type Caps = {
	clock: () -> number,
	passed: Passed?,
	budget: number?,
	underLoad: UnderLoad?,
	sets: number, -- The calls of Relay.setBudget and Relay.setUnderLoad since start
	running: number?, -- The budget the run being taken began under, which its finish reads
	ranAfter: number, -- And the seams' calls before it, so a finish after another call neither measures nor judges
	began: number,
	measured: number, -- Its seconds so far, Relay.run's own and then its finish's
	left: number, -- Its viewers left
	handed: number, -- Its worker turns handed in
	first: number, -- How far past the cursor the first viewer it left stands in its list, math.huge for none
	lefts: { [Key]: number }, -- So its turn the run after follows one it missed
	away: { [Key]: boolean }, -- Its worker viewers left
	guarded: { [Key]: boolean },
	order: { number }, -- Places from 1 in its list
	free: { boolean }, -- By place in order: whether the budget may leave that viewer
	cursor: number,
	hand: number?,
	overs: number,
	unders: number,
	lowered: boolean,
	totalLeft: number,
	totalOver: number,
	halved: number, -- The runs taken with the farthest band lowered
}

-- The relay's clocks with relay.clocks on
export type Clock = {
	on: boolean,
	laps: buffer,
	rings: { [string]: ClockRing },
	capacity: number,
	pending: boolean,
	from: number,
	dispatched: number,
	landed: number,
	workers: number,
}

-- Each slot's last sample for its footsteps
export type Samples = {
	positions: { vector },
	materials: { Enum.Material }, -- The ground it last stood on
	runs: buffer, -- u32: the run it was sampled at, 0 for never
	lives: buffer, -- u8
	epochs: buffer, -- u8
	jumps: buffer, -- u8
	lands: buffer, -- u8
	stepping: buffer, -- u8: 1 when it stood in a gait that steps
	walked: buffer, -- f64: studs since its last step
}

-- The sections the relay's clocks time, and the members Relay/init.luau defines
export type Own = {
	CLOCKS: { string },
	useWorkers: (on: boolean) -> (),
	homes: () -> (number, { number }, number),
	setBands: (bands: { Band }, edges: { Edge }) -> (),
	bands: () -> ({ Band }, { Edge }),
	setCrowd: (crowd: Crowd?) -> (),
	crowd: () -> Crowd?,
	setBudget: (seconds: number?) -> (),
	budget: () -> number?,
	setUnderLoad: (underLoad: UnderLoad?) -> (),
	underLoad: () -> UnderLoad?,
	runs: () -> (number, boolean),
	counts: () -> (number, number, number, number),
	caps: () -> (number, number, number),
	clocks: () -> { [string]: ClockRing },
	clocked: (name: string, seconds: number) -> (),
}

-- The member Relay/Start.luau defines
export type Start = {
	start: (
		settings: Settings,
		send: (keys: { Key }, data: buffer) -> (),
		sendWithheld: (keys: { Key }, data: buffer) -> (),
		traffic: (key: Key) -> number,
		isHidden: (viewer: Viewer, slot: number) -> boolean,
		answers: ((viewers: { Viewer }) -> Answers)?,
		asked: ((viewer: Viewer, slots: { number }, count: number) -> ())?,
		passed: Passed?
	) -> (),
}

-- The member Relay/Run.luau defines
export type Run = {
	run: (
		tick: number,
		viewers: { Viewer },
		states: { [number]: State },
		commands: { [number]: Command },
		platforms: Platforms?
	) -> (),
}

-- The members Relay/Landing.luau defines
export type Landing = {
	finish: () -> boolean,
	drop: () -> (),
}

-- The members Relay/Seams.luau defines
export type Seams = {
	setLook: (slot: number, look: Values) -> (),
	setInvisible: (slot: number, on: boolean) -> (),
	shotNear: (key: Key, slot: number) -> (),
	reveal: (slot: number) -> (),
	revealAll: (key: Key) -> (),
	setDistance: (key: Key, distance: number) -> (),
	remove: (key: Key) -> (),
}

-- The members Relay/Queries.luau defines
export type Queries = {
	isSent: (key: Key, slot: number) -> boolean,
	viewersOf: (slot: number) -> { Key },
	keyframe: (key: Key, platforms: { Keyframe.Platform }?, gravity: number?) -> buffer,
	wearing: (slot: number) -> (buffer, buffer),
}

export type Relay = {
	CLOCKS: index<Own, "CLOCKS">,
	useWorkers: index<Own, "useWorkers">,
	homes: index<Own, "homes">,
	setBands: index<Own, "setBands">,
	bands: index<Own, "bands">,
	setCrowd: index<Own, "setCrowd">,
	crowd: index<Own, "crowd">,
	setBudget: index<Own, "setBudget">,
	budget: index<Own, "budget">,
	setUnderLoad: index<Own, "setUnderLoad">,
	underLoad: index<Own, "underLoad">,
	runs: index<Own, "runs">,
	counts: index<Own, "counts">,
	caps: index<Own, "caps">,
	clocks: index<Own, "clocks">,
	clocked: index<Own, "clocked">,
	start: index<Start, "start">,
	run: index<Run, "run">,
	finish: index<Landing, "finish">,
	drop: index<Landing, "drop">,
	setLook: index<Seams, "setLook">,
	setInvisible: index<Seams, "setInvisible">,
	shotNear: index<Seams, "shotNear">,
	reveal: index<Seams, "reveal">,
	revealAll: index<Seams, "revealAll">,
	setDistance: index<Seams, "setDistance">,
	remove: index<Seams, "remove">,
	isSent: index<Queries, "isSent">,
	viewersOf: index<Queries, "viewersOf">,
	keyframe: index<Queries, "keyframe">,
	wearing: index<Queries, "wearing">,
}

return {}
