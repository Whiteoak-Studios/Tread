--[[
    Anti-ESP's types: the answers its callers name through it, what its
    files share, and the members each of its files defines, one part a
    file, with the table the module returns, their join
--]]

--!strict
--!native
local Config = require(script.Parent.Parent.Parent.Parent.Config)
local Public = require(script.Parent.Parent.Parent.Parent.Types)
local Relay = require(script.Parent.Parent.Parent.Relay)
local State = require(script.Parent.Parent.Parent.Parent.Step.State)
local Tap = require(script.Parent.Parent.Parent.Parent.Codec.Tap)

type Posture = State.Posture
type Reason = Tap.Reason
type ServerSettings = Config.ServerSettings
type Shared = Config.Shared
type State = State.State
type Viewer = Relay.Viewer
type World = State.World

type Bot = { Name: string }

-- Whether a ray along direction met an occluder
export type Blocked = (origin: vector, direction: vector) -> boolean

-- The player or bot a viewer is, by which anti-ESP keeps its pairs
export type Key = Player | Bot

-- What a ray met: the instance, or whether it met anything
export type Met = Instance | boolean | nil

-- What a ray along direction met
export type Query = (origin: vector, direction: vector) -> Met

-- What isHidden would answer for each viewer handed to AntiEsp.answers, each buffer reused by its next call
export type Answers = {
	kinds: buffer, -- u8 by slot: 0 free, 1 player, 2 sleeper or body, 3 NPC
	teams: buffer, -- f64 by slot: the team its current life carries, NaN for none
	visible: buffer, -- A row of ROW_BYTES by each viewer's place in the list from 0: bit slot % 8 of byte slot // 8
	quiet: buffer, -- Laid out as visible: set where an ask would only stamp its pair asked, read as if no team matched
}

-- What anti-ESP keeps for one viewer, made at its first pair and reused for another once it leaves
export type Sight = {
	viewer: Viewer, -- The table the relay last asked with, which the server handle refills each relay tick
	live: boolean, -- False once it leaves, until another viewer takes its place
	targets: buffer, -- u32: its pair with each slot, NONE for none
	slice: number, -- The slice its eye was last found in
	eye: vector, -- Where its rays start this slice: its cleared eye, or where it stands while it has no body
	drift: vector, -- How far its body moves over the look-ahead
	stamp: number, -- Moves on while verdict memory is on whenever a slice finds its eye or drift otherwise
	lookAhead: number, -- Its round trip held to the settings' clamp, in seconds
	cleared: vector, -- Its body's cleared eye, kept through the world's tick it was found on
	clearedFor: State?, -- The body it was found for, nil until one is found and once a move drops it
	clearedGeometry: number, -- Edits can change the eye even before the next fixed step
	clearedTick: number, -- The world's unwrapped tick it was found on
	clearedChanges: number, -- And the body's slot's changes in the slot table then
	groups: number, -- The first of its sleeper groups, NONE for none
	group: number, -- The group its sleeper pairs tested in groupSlice joined
	groupSlice: number,
	anchor: vector, -- Where it stood when its groups were last measured
	margin: number, -- How far it may walk from there before any waiting group of its could be due
	dirty: boolean, -- A group of its went back to waiting, so its groups are measured again
}

-- One schedule's entries in due order, each a pair and the stamp it was scheduled under
export type Queue = {
	ids: { number },
	stamps: { number },
	times: { number },
	head: number, -- The first entry not yet taken
	tail: number, -- The last entry, below head while it is empty
}

-- A heap of entries, the lowest key first, each an id and the stamp it was added under
export type Heap = {
	ids: { number },
	stamps: { number },
	keys: { number },
	count: number,
	stale: number, -- Entries whose pair has a newer stamp, which a due heap is cleared of once they outnumber the rest
}

-- One posture's aim points as a test reads them, each field an array by the point's place in the settings' list
export type Aim = {
	ups: { number }, -- Studs above the feet
	sides: { number }, -- Studs to the viewer's right, across the line from its eye to the target
	leads: { boolean }, -- Cast from the eye moved over the look-ahead to the end moved by the target's velocity
	count: number,
}

-- What verdict memory keeps for each player pair, each field an array by the pair's index
export type Keeps = {
	sights: { number }, -- Its viewer's sight's stamp when its rays were last aimed
	slots: { number }, -- And its target's slot's
	epochs: { number }, -- The geometry epoch its kept answer holds for, NONE for no answer
	opens: { boolean }, -- That answer: whether a ray was open
	boxEpochs: { number }, -- The epoch its kept box was learned under, NONE for none
	boxes: buffer, -- Its box at BOX_BYTES a pair from its index less 1, grown as boxes are kept
}

-- Each slot's target as verdict memory's last test of it saw it, each field an array by the slot plus 1
export type Standings = {
	stamps: { number }, -- Moves on whenever a test finds it otherwise
	positions: { vector },
	velocities: { vector },
	postures: { Posture },
	swims: { boolean },
}

-- A slice running whole, which stops each of its four steps at its deadline, and where a cut left them
export type WholeState = {
	on: boolean,
	from: number, -- The step the next slice begins at, its place in Steps: the first unless the last slice was cut
	walk: number, -- The place in sights the walk starts from, where a cut walk stopped, 1 once a walk ends
	drain: number, -- The place in queues the drains start from, the queue after a cut one, 1 once the drains end
	cuts: number, -- The slices the deadline cut short, since start, as AntiEsp.cuts gives them
}

-- One of a slice's four steps, run on the schedule's clock now, stopping at the deadline read on clock while whole. It
-- gives whether the deadline stopped it with work left, whether it took any item first, and whether that counts the
-- slice as cut
export type Step = (
	world: World,
	now: number,
	deadline: number,
	whole: boolean,
	clock: () -> number
) -> (boolean, boolean, boolean)

-- The members AntiEsp/init.luau defines
export type Own = {
	start: (
		settings: { shared: Shared, server: ServerSettings },
		world: World,
		states: { [number]: State },
		blocked: Blocked,
		occluder: Query?,
		clock: (() -> number)?
	) -> (),
	useWhole: (on: boolean) -> (),
	wholeOn: () -> boolean,
	near: () -> (number, number),
	counts: () -> (number, number, number),
	cuts: () -> number,
	lying: () -> (number, number),
	terrain: () -> (number, number, number),
	rays: () -> number,
	aimPoints: (eye: vector, target: State, into: { vector }) -> number,
}

-- The members AntiEsp/Asks.luau defines
export type Asks = {
	isHidden: (viewer: Viewer, slot: number) -> boolean,
	asked: (viewer: Viewer, slots: { number }, count: number) -> (),
	passed: (viewer: Viewer, slots: { number }, count: number) -> (),
}

-- The members AntiEsp/Verdicts.luau defines
export type Verdicts = {
	reason: (key: Key, slot: number) -> Reason,
	answers: (viewers: { Viewer }) -> Answers,
}

-- The member AntiEsp/Slice.luau defines
export type Slice = {
	run: (budget: number, now: number, tick: number?) -> (),
}

-- The members AntiEsp/Memory.luau defines
export type Memory = {
	useMemory: (on: boolean) -> (),
	memoryOn: () -> boolean,
	occludersChanged: () -> (),
	memory: () -> (number, number),
}

-- The members AntiEsp/Changes.luau defines
export type Changes = {
	enlist: (viewer: Viewer) -> (),
	revision: () -> number,
	occlusionChanged: (oldBounds: Public.OcclusionBounds?, newBounds: Public.OcclusionBounds?) -> (),
	setTeam: (slot: number, team: number?) -> (),
	moved: (slot: number) -> (),
	leave: (key: Key) -> (),
	hold: () -> (),
	release: () -> (),
}

export type AntiEsp = {
	start: index<Own, "start">,
	useWhole: index<Own, "useWhole">,
	wholeOn: index<Own, "wholeOn">,
	near: index<Own, "near">,
	counts: index<Own, "counts">,
	cuts: index<Own, "cuts">,
	lying: index<Own, "lying">,
	terrain: index<Own, "terrain">,
	rays: index<Own, "rays">,
	aimPoints: index<Own, "aimPoints">,
	isHidden: index<Asks, "isHidden">,
	asked: index<Asks, "asked">,
	passed: index<Asks, "passed">,
	reason: index<Verdicts, "reason">,
	answers: index<Verdicts, "answers">,
	run: index<Slice, "run">,
	useMemory: index<Memory, "useMemory">,
	memoryOn: index<Memory, "memoryOn">,
	occludersChanged: index<Memory, "occludersChanged">,
	memory: index<Memory, "memory">,
	enlist: index<Changes, "enlist">,
	revision: index<Changes, "revision">,
	occlusionChanged: index<Changes, "occlusionChanged">,
	setTeam: index<Changes, "setTeam">,
	moved: index<Changes, "moved">,
	leave: index<Changes, "leave">,
	hold: index<Changes, "hold">,
	release: index<Changes, "release">,
}

return {}
