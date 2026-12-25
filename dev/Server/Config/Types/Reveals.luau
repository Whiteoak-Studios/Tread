--[[
    G8's late reveals: what a viewer holds, sights, counts and times, and
    the functions each of the probe's files defines, one part per file,
    with the table the module returns, their join
--]]

--!strict
--!native
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)
local Volt = require(Packages.Volt)

local RevealShapes = require(ServerScriptService.Server.Config.Types.RevealShapes)

type Episode = RevealShapes.Episode
type Free = RevealShapes.Free
type Pair = RevealShapes.Pair
type Placement = RevealShapes.Placement
type Sighting = RevealShapes.Sighting
type Sizes = RevealShapes.Sizes

-- Whom a watch observes: a real player, or one of Volt's bots
export type Key = Player | Volt.Bot

-- What a viewer holds: each slot it is currently sent, with the generation of the life it is sent
export type Held = { [number]: number }

-- True when a ray from origin along direction, its whole length, meets an occluder, as Engine.occlusion's test is
export type Blocked = (origin: vector, direction: vector) -> boolean

-- The fields of the step's state AntiEsp.aimPoints reads, which the harness fills from a public state
export type Aimed = {
	position: vector, -- The feet
	velocity: vector,
	posture: Tread.Posture,
	mode: Tread.Mode,
}

-- What the bot harness's runs call around their window
export type Probe = {
	start: (entries: { any }) -> (), -- After the warm-up's stats read, with the fleet's entries
	stop: (samples: { [string]: { number } }) -> string, -- After the window, with every figure it read
}

-- One relay tick of the timing's ring: its clocks, and by id the root across the ground of each character a real
-- player's look read on it
export type Stamp = {
	tick: number, -- The relay tick it holds, NO_TICK before its first
	at: number, -- os.clock at the PreSimulation of the frame that ran it
	shared: number, -- GetServerTimeNow then
	sentAt: number, -- os.clock at its first sink, after the flush that sent its blocks or, with a round out, the finish's
	sentShared: number, -- GetServerTimeNow then
	x: { [number]: number },
	z: { [number]: number },
}

-- One reveal of an enemy to a real player: the ticks it was seen, cleared and sent on with their clocks, and the
-- client's report of its draw
export type Reveal = {
	slot: number,
	id: number, -- The target's, its slot plus its generation times SLOT_IDS
	tick: number, -- The relay tick it was sent on
	sentAt: number, -- That tick's clocks at its first sink
	sentShared: number,
	distance: number, -- Studs root to root on that tick

	-- The tick anti-ESP's reason first read Clear or FailOpen since it last read Hidden or Untested, or its own with
	-- none, os.clock at that tick's frame's PreSimulation, and the reason on that tick
	cleared: number,
	clearedAt: number,
	reason: string,

	-- The first tick of the run the exact test found the target visible in, nil while it seeks and once it never was,
	-- that tick's clocks at its frame's PreSimulation, and the target's root across the ground on it
	seen: number?,
	seenAt: number,
	seenShared: number,
	seenX: number,
	seenZ: number,

	seeking: number, -- Sent ticks after its own it still tests the target on, 0 once seen, given up or hidden
	report: string?, -- Drawn or Undrawn once its report is heard, nil while none is
	arrived: number, -- The report's fields, as Report gives them
	drawn: number,
	waited: number,
	render: number,
	x: number,
	z: number,
	-- The server's root across the ground lerped to the draw, nil past the ring, while the report waits for a tick after
	-- its draw, or with no Drawn report
	drawX: number?,
	drawZ: number?,
}

-- What a real player's pair with one target's life keeps for the timing from tick to tick
export type Timed = {
	sent: boolean?, -- Whether its last tick was sent, nil before its first
	distance: number, -- Studs root to root on its last tick

	-- The first tick of its open run of visible unsent ticks, nil outside one, that tick's clocks at its frame's
	-- PreSimulation, and the target's root across the ground on it
	since: number?,
	sinceAt: number,
	sinceShared: number,
	sinceX: number,
	sinceZ: number,

	-- The first tick the reason read Clear or FailOpen since it last read Hidden or Untested, nil before one, with its
	-- frame's os.clock and the reason
	cleared: number?,
	clearedAt: number,
	clearedReason: string,

	reveal: Reveal?, -- Its newest reveal while that seeks the target
}

-- A real player's timing: the hold its watch keeps, each pair's by the target's id, and by slot each reveal still
-- waiting for the client's report, a newer one of the slot taking the older's place
export type Viewing = {
	held: Held,
	pairs: { [number]: Timed },
	pending: { [number]: Reveal },
}

-- A real player's report on revealDrawn, its fields in the event's order: times on the client's GetServerTimeNow, as
-- it fired, as the reveal arrived and as the rig was drawn, waited in the client's os.clock seconds, the drawn pose's
-- render time in relay ticks by the low 16 bits a block carries, and the rig's root across the ground
export type Report = {
	window: number,
	kind: string, -- Drawn, Undrawn or Steady
	slot: number,
	sent: number,
	arrived: number, -- 0 for Steady, as waited is
	drawn: number,
	waited: number,
	render: number, -- 0 for Undrawn, as x and z are
	x: number,
	z: number,
}

-- An always-sent enemy's rig as a real player's client sampled it, in ms and studs
export type Sample = {
	near: boolean, -- Within the radius root to root on its pair's newest tick
	lag: number, -- From the server's clock at its render time to its draw
	fromRender: number, -- The rig against the server's root at its render time
	atDraw: number, -- And at its draw
}

-- A report heard while its draw, or a Steady sample's render time, was at or past the ring's newest tick, kept until
-- a later tick's stamp, its roots in, holds it
export type Waiting = {
	reveal: Reveal?, -- A Drawn report's reveal, which holds its draw, nil for a Steady sample
	viewing: Viewing, -- The real player's, whose pair puts a sample near or far
	report: Report,
	id: number, -- The target's
}

-- A window's reveal timing across its real players, with one ring of ticks for all of them
export type Timing = {
	window: number, -- The window number its reports carry, 0 while none is open
	players: number, -- Real players watched
	near: number, -- Studs root to root a near reveal or sample is within, anti-ESP's nearRadius
	interval: number, -- Seconds a relay tick
	baseline: boolean, -- Whether the always-sent samples are kept
	ring: { Stamp },
	newest: number, -- The newest tick stamped, NO_TICK before the first
	reveals: { Reveal }, -- Every reveal to its real players, in the order they were sent
	samples: { Sample },

	-- In seconds, the most any report's send ran ahead of its arrival, which the clock offset is at least, over ups
	-- reports, and the least any matched reveal's trip took, which the offset is at most, over downs
	lo: number,
	ups: number,
	hi: number,
	downs: number,

	past: number, -- Draws and samples the ring held no ticks around, met against it
	waiting: { Waiting }, -- Reports heard before the ring held a tick after them, in the order heard
}

-- A timed reveal's legs in ms, and in studs its rig against the server's root when seen and at the draw
export type Legs = {
	verdict: number, -- Seen to verdict
	send: number, -- Verdict to send
	arrival: number, -- Send to arrival
	draw: number, -- Arrival to draw
	total: number, -- Seen to draw, end to end
	late: number, -- The first drawn pose's render time against the tick the target was seen
	fromSeen: number,
	atDraw: number?, -- nil past the ring or while its report waits
}

-- One observed viewer of the G8 load
export type Watch = {
	key: Key,
	name: string,
	real: boolean,
	character: () -> Tread.Character?, -- Read each tick, since a real player's may change
	keyframe: () -> { [string]: any }, -- The viewer's keyframe, decoded, which its hold is seeded from
	seeded: boolean, -- Whether its sink's first call has seeded its hold
	held: Held,
	bodies: { [number]: Pair }, -- The body set's, by the target's id
	hulls: { [number]: Pair }, -- The hull set's
	viewing: Viewing?, -- A real player's reveal timing, nil for a bot, whose ticks the timing adds nothing to
	stop: () -> (),
}

-- What each observed viewer's tick reads and fills, shared by every watch of one probe
export type Looking = {
	targets: { Tread.Target }, -- Every target, read once a relay tick by its first sink
	blocked: Blocked,
	enter: number, -- Studs root to root past which a target is out of relevancy
	found: { Episode },
	body: Sighting, -- Each set's sighting, refilled for every pair
	hull: Sighting,
	reason: (key: Key, slot: number) -> string, -- Anti-ESP's reason for a pair
	isSent: (key: Key, slot: number) -> boolean, -- Whether the relay holds a viewer sent a slot's current life
	timing: Timing,
	checked: number, -- Viewers' sent sets checked against the relay's, one a watch on every CHECK-th relay tick
	apart: number, -- Those that stood apart from it on any target
}

export type Own = {
	probe: (name: string?, baseline: boolean?) -> Probe,
}

export type Hold = {
	seed: (held: Held, keyframe: { [string]: any }) -> (),
	apply: (held: Held, frame: { [string]: any }) -> (),
	watcher: (
		key: Key,
		name: string,
		real: boolean,
		character: () -> Tread.Character?,
		keyframe: () -> { [string]: any }
	) -> Watch,
	take: (watch: Watch, frame: { [string]: any }) -> (),
}

export type Look = {
	visible: (eye: Vector3, box: Tread.Box, blocked: Blocked, inset: number) -> (boolean, number),
	bodyVisible: (eye: vector, ends: { vector }, count: number, blocked: Blocked) -> (boolean, number),
	adapt: (into: Aimed, state: Tread.State) -> (),
	sight: (body: Sighting, hull: Sighting, eye: Vector3, target: Tread.State, blocked: Blocked) -> (),
	look: (looking: Looking, watch: Watch, tick: number) -> (),
}

export type Episodes = {
	pair: () -> Pair,
	sighting: (set: string) -> Sighting,
	track: (
		pair: Pair,
		seen: Sighting,
		grace: number,
		found: { Episode },
		viewer: string,
		target: string,
		real: boolean
	) -> (),
	wantsReason: (body: Pair, hull: Pair, bodySeen: Sighting, hullSeen: Sighting) -> boolean,
}

export type Markers = {
	place: (marker: CFrame, free: Free, sizes: Sizes) -> Placement,
}

export type Lines = {
	describe: (episode: Episode) -> string,
	byPoint: (episodes: { Episode }, name: string?) -> string,
	ends: (episodes: { Episode }, near: number, samples: { [string]: { number } }, name: string?) -> string,
	counts: (found: { Episode }, pooled: { Episode }, hours: number, realHours: number, pooledHours: number) -> string,
}

export type Ticks = {
	timing: (near: number, interval: number, baseline: boolean) -> Timing,
	viewing: (held: Held) -> Viewing,
	seeks: (viewing: Viewing, id: number, sent: boolean) -> boolean,
	timeTick: (
		timing: Timing,
		viewing: Viewing,
		stamp: Stamp,
		slot: number,
		id: number,
		sent: boolean,
		visible: boolean,
		reason: string,
		x: number,
		z: number,
		distance: number
	) -> (),
	atShared: (ring: { Stamp }, id: number, shared: number) -> (boolean, number, number),
	atRender: (timing: Timing, id: number, render: number) -> (boolean, number, number, number),
}

export type Draws = {
	stamp: (timing: Timing, tick: number, at: number, shared: number, sentAt: number, sentShared: number) -> Stamp,
	heard: (timing: Timing, viewing: Viewing, report: Report, received: number, reason: string?) -> (),
}

export type TimingLine = {
	legs: (reveal: Reveal, interval: number) -> Legs,
	timingLine: (timing: Timing, name: string?) -> string,
}

export type Openings = {
	openings: (limit: number?) -> (boolean, string),
}

export type Reveals = {
	probe: index<Own, "probe">,
	seed: index<Hold, "seed">,
	apply: index<Hold, "apply">,
	watcher: index<Hold, "watcher">,
	take: index<Hold, "take">,
	visible: index<Look, "visible">,
	bodyVisible: index<Look, "bodyVisible">,
	adapt: index<Look, "adapt">,
	sight: index<Look, "sight">,
	look: index<Look, "look">,
	pair: index<Episodes, "pair">,
	sighting: index<Episodes, "sighting">,
	track: index<Episodes, "track">,
	wantsReason: index<Episodes, "wantsReason">,
	place: index<Markers, "place">,
	describe: index<Lines, "describe">,
	byPoint: index<Lines, "byPoint">,
	ends: index<Lines, "ends">,
	counts: index<Lines, "counts">,
	timing: index<Ticks, "timing">,
	viewing: index<Ticks, "viewing">,
	seeks: index<Ticks, "seeks">,
	timeTick: index<Ticks, "timeTick">,
	atShared: index<Ticks, "atShared">,
	atRender: index<Ticks, "atRender">,
	stamp: index<Draws, "stamp">,
	heard: index<Draws, "heard">,
	legs: index<TimingLine, "legs">,
	timingLine: index<TimingLine, "timingLine">,
	openings: index<Openings, "openings">,
}

return {}
