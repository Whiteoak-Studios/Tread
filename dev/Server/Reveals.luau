--[[
    G8's late reveals: each viewer's hold rebuilt from the relay tap, each
    unsent enemy tested at anti-ESP's body points and its hull's, episodes
    counted two ways, the reveal timing, and the doorway and window check
--]]

--!strict
--!native
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)
local Volt = require(Packages.Volt)

local Engine = require(Packages.Tread.Step.Engine)
local Math = require(Packages.Tread.Step.Math)
local Sequence = require(Packages.Tread.Codec.Sequence)
local Programs = require(ServerScriptService.Server.Bots.Programs)

-- Requiring each finds the module the running server started: anti-ESP's verdicts each episode names, and the
-- relay's sent sets the probe checks its own against
local AntiEsp = require(Packages.Tread.Server.AntiEsp)
local Relay = require(Packages.Tread.Server.Relay)

local VIEWERS: number = require(ServerScriptService.Server.Config.Reveals).viewers
local CHECK: number = require(ServerScriptService.Server.Config.Reveals).check
local GROUP: string = require(ServerScriptService.Server.Config.Reveals).group
local BODY: { string } = require(ServerScriptService.Server.Config.Reveals).body
local INSET: number = require(ServerScriptService.Server.Config.Reveals).inset
local GRACE: number = require(ServerScriptService.Server.Config.Reveals).grace
local LONGEST: number = require(ServerScriptService.Server.Config.Reveals).longest
local OpeningsConfig = require(ServerScriptService.Server.Config.Reveals).openings
local TimingConfig = require(ServerScriptService.Server.Config.Reveals).timing

local ATTRIBUTE: string = TimingConfig.attribute
local AHEAD: number = TimingConfig.ahead
local RING: number = TimingConfig.ring
local WAIT: number = TimingConfig.wait
local PER_SECOND: number = TimingConfig.rate.perSecond
local BURST: number = TimingConfig.rate.burst

local FOLDERS: { { string } } = OpeningsConfig.folders
local BATCH: number = OpeningsConfig.batch
local SETTLE: number = OpeningsConfig.settle
local HOLD: number = OpeningsConfig.hold
local PROBE: number = OpeningsConfig.probe
local VIEW: number = OpeningsConfig.view
local MARGIN: number = OpeningsConfig.margin
local INSIDE: number = OpeningsConfig.inside
local PLATFORM: Vector3 = OpeningsConfig.platform
local LIFT: number = OpeningsConfig.lift
local VERSION: number = Tread.CODEC_VERSION
local SLOT_IDS: number = 4096 -- A character's id is its slot plus its generation times this, as the record packs it
local SECONDS_PER_HOUR: number = 3600
local MILLISECONDS: number = 1000
local P50: number = 0.5
local P95: number = 0.95
local WORST: number = 1 -- The share of the reads at or under the worst
local LEVEL: number = 1e-6 -- Below this a marker's axis flattened onto the ground has no direction
local SEED: number = 1 -- An idle bot draws nothing, so its seed never matters
local FOLDER: string = "Openings" -- The folder the check lays its platforms in
local OPENINGS_GROUP: string = "openings" -- What the fleet's entries call the check's bots
local LABEL: string = "Openings" -- What the check's lines are headed with
local ON_WORKERS: boolean = true -- The check's bots' views go on the relay's workers, where the server started some
local SEPARATOR: string = "; " -- Between the parts of one line
local CENTER: number = 1 -- The hull's center, the first of its points
local BODY_SET: string = "body" -- The points anti-ESP aims at, which G8's line counts
local HULL_SET: string = "hull" -- The hull's center and corners
local HULL_ONLY: string = "hull only" -- The summary's group of hull reveals that began with no body point open
local GROUPS: { string } = { BODY_SET, HULL_SET, HULL_ONLY } -- In the order the summary prints them
local READINGS: { string } = { "lenient", "strict" } -- Each reading, in the order the summary prints them
local LEVELS: { number } = { 1, -1 } -- The corners' shares up the hull, the top four first, as the summary groups them
local NAME: string = "G8" -- What a probe's lines are headed with when it is given no name
local SENT: string = "sent" -- A lenient episode ended on a tick its viewer was sent the target
local UNSEEN: string = "unseen" -- One ended on an unsent tick the target wasn't visible
local NO_TICK: number = -1 -- A ring entry's tick before its first
local WINDOWS: number = 65535 -- The window numbers revealDrawn's u16 holds, counted from 1 so none is 0
local EVENT: string = "revealDrawn" -- The dev scope's event each real player's client reports its draws on

-- The stats figures the line by distance, length and end gives the p50 and p95 of over the window's reads, the relay's
-- budget's and anti-ESP's
local FIGURES: { string } = {
	"relayOver",
	"relayLeft",
	"farHalved",
	"antiEspTests",
	"antiEspHidden",
	"antiEspFailOpens",
}

-- The hull's center, then its eight corners, as shares of its half size along its own axes, its -Z the way it faces
-- and its +X its right
local POINTS: { Vector3 } = {
	Vector3.zero,
	Vector3.new(-1, -1, -1),
	Vector3.new(-1, -1, 1),
	Vector3.new(-1, 1, -1),
	Vector3.new(-1, 1, 1),
	Vector3.new(1, -1, -1),
	Vector3.new(1, -1, 1),
	Vector3.new(1, 1, -1),
	Vector3.new(1, 1, 1),
}

type Key = Player | Volt.Bot

-- What a viewer holds: each slot it is currently sent, with the generation of the life it is sent
export type Held = { [number]: number }

-- True when a ray from origin along direction, its whole length, meets an occluder, as Engine.occlusion's test is
export type Blocked = (origin: vector, direction: vector) -> boolean

-- How far a cast from origin along direction, its whole length, gets before it meets the world
export type Free = (origin: Vector3, direction: Vector3) -> number

-- The fields of the step's state AntiEsp.aimPoints reads, which the harness fills from a public state
export type Aimed = {
	position: vector, -- The feet
	velocity: vector,
	posture: Tread.Posture,
	mode: Tread.Mode,
}

-- One episode of a target visible to a viewer that isn't sent it, under one set of points
export type Episode = {
	set: string, -- body or hull
	reading: string, -- lenient or strict
	viewer: string,
	target: string,
	real: boolean, -- Whether the viewer is a real player
	distance: number, -- Studs from the viewer's eye to the target's hull center at its start
	point: number, -- The index in its set of the point whose ray opened at its start
	height: number, -- That point's height over the target's feet, in studs
	speed: number, -- The target's speed across the ground at its start, in studs a second
	start: number, -- The relay tick it began on
	length: number, -- Relay ticks it lasted
	reason: string, -- Anti-ESP's reason for the pair at its start
	hullOnly: boolean, -- A hull episode that began with no body point open

	-- How a lenient episode ended, sent or unseen, and anti-ESP's reason for the pair on that tick. Both stay nil on a
	-- strict one, and on a lenient one still open, whose target left relevancy, died or left, or the window stopped
	ended: string?,
	endReason: string?,
}

-- One tick's look at a pair under one set, which the harness refills for each
export type Sighting = {
	set: string, -- body or hull, which a refill never changes
	tick: number,
	sent: boolean,
	visible: boolean, -- Read only while unsent
	distance: number, -- Read only while visible and unsent, as is each field after it but the reason
	point: number, -- The index in its set of the first point whose ray was open
	height: number, -- That point's height over the target's feet, in studs
	speed: number, -- The target's speed across the ground, in studs a second
	reason: string, -- Read at least on each tick Reveals.wantsReason gives true for, sent or not
	hullOnly: boolean, -- A hull sighting with no body point open on its tick
}

-- What one viewer and one target's life keep from tick to tick
export type Pair = {
	unsentSince: number?, -- The tick its unsent stretch began, nil while sent
	opening: Sighting?, -- A copy of its run of visible and unsent ticks' first sighting, nil outside one
	lenient: Episode?, -- The lenient episode its run counted, nil before the run passes the grace
	strict: Episode?, -- The strict episode under way
}

-- What the bot harness's runs call around their window
export type Probe = {
	start: (entries: { any }) -> (), -- After the warm-up's stats read, with the fleet's entries
	stop: (samples: { [string]: { number } }) -> string, -- After the window, with every figure it read
}

-- The sizes a placement stands its two bodies by
export type Sizes = {
	probe: number,
	view: number,
	margin: number,
	inside: number,
	radius: number,
	standing: number, -- The standing hull's height
	eye: number, -- The standing eye's height over the feet
}

-- Where one opening's pair stands: the axis through it toward the viewer, and each body's feet
export type Placement = {
	normal: Vector3,
	target: Vector3,
	viewer: Vector3,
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

-- One opening's pair in the doorway and window check
type Opening = {
	marker: BasePart,
	placement: Placement,
	target: Tread.Character?,
	viewer: Tread.Character?,
	key: Key?,
	held: Held,
	stop: (() -> ())?,
	seen: boolean, -- Whether the body set ever found its target visible
	failed: boolean, -- Whether it ever did while the viewer wasn't sent it
	hullFailed: boolean, -- Whether the hull set ever did
	failOpens: number, -- Ticks the pair was sent by failing open
}

-- One test's aim ends, and the fields of its target's step state that AntiEsp.aimPoints reads, refilled by each test
local Ends: { vector } = {}
local AimTarget: Aimed = { position = vector.zero, velocity = vector.zero, posture = "Stand", mode = "Ground" }

local Window: number = 0 -- The newest window number given on this server, so a late report of an older one matches none
local Listening: (() -> ())? = nil -- Disconnects the one revealDrawn listener its SingleSync call holds, while a probe has it

local Reveals = {}

--[[
    Seeds what a viewer holds from its keyframe, decoded: every character
    it is currently sent, those marked withheld from a spectate's target
    left out
--]]

function Reveals.seed(held: Held, keyframe: { [string]: any })
	table.clear(held)

	for _, character: { [string]: any } in keyframe.characters do
		if not character.withheld then
			held[character.record.slot] = character.record.generation
		end
	end
end

--[[
    What one relay tick's tap frame, decoded, changes in what a viewer
    holds: a reveal starts a slot's life's stretch, and a hide of that life
    ends it, a repeated pending one changing nothing
--]]

function Reveals.apply(held: Held, frame: { [string]: any })
	for _, block: { [string]: any } in frame.blocks do
		for _, hide: { [string]: any } in block.hides do
			if held[hide.slot] == hide.generation then
				held[hide.slot] = nil
			end
		end

		for _, reveal: { [string]: any } in block.reveals do
			held[reveal.slot] = reveal.generation
		end
	end
end

--[[
    A watch of one viewer before its first relay tick: its hold empty until
    its sink's first call seeds it from the keyframe given, and a real
    player's reveal timing over that hold
--]]

function Reveals.watcher(
	key: Key,
	name: string,
	real: boolean,
	character: () -> Tread.Character?,
	keyframe: () -> { [string]: any }
): Watch
	local held: Held = {}
	local viewing: Viewing? = nil
	if real then
		viewing = Reveals.viewing(held)
	end

	return {
		key = key,
		name = name,
		real = real,
		character = character,
		keyframe = keyframe,
		seeded = false,
		held = held,
		bodies = {},
		hulls = {},
		viewing = viewing,
		stop = function () end,
	}
end

--[[
    One relay tick's tap frame, decoded, into what a watch's viewer holds:
    its first call seeds the hold from the keyframe taken then, once the
    tick's relay has landed, since a view on a relay worker reads as of the
    run before while a round is out, and a sink connected then is handed
    none of that round's blocks a change record rode in, or none at all
    when no sink observed anything at its dispatch. Every call applies the
    frame
--]]

function Reveals.take(watch: Watch, frame: { [string]: any })
	if not watch.seeded then
		watch.seeded = true
		Reveals.seed(watch.held, watch.keyframe())
	end

	Reveals.apply(watch.held, frame)
end

--[[
    The hull set's test: rays from the eye to the hull's center and then its
    eight corners, each pulled inset studs inside, and whether one was open,
    with the rays cast, the test stopping at the first open one, so a
    visible hull's count is its open point's index in POINTS
--]]

function Reveals.visible(eye: Vector3, box: Tread.Box, blocked: Blocked, inset: number): (boolean, number)
	local half: Vector3 = box.size / 2 - Vector3.one * inset
	local origin: vector = Engine.toVector(eye)

	for index: number, share: Vector3 in POINTS do
		local point: Vector3 = box.cframe * (half * share)
		if not blocked(origin, Engine.toVector(point - eye)) then
			return true, index
		end
	end

	return false, #POINTS
end

--[[
    The body set's test: rays from the eye to the first count aim ends, and
    whether one was open, with the rays cast, the test stopping at the first
    open one, so a visible body's count is its open point's index
--]]

function Reveals.bodyVisible(eye: vector, ends: { vector }, count: number, blocked: Blocked): (boolean, number)
	for index: number = 1, count do
		if not blocked(eye, ends[index] - eye) then
			return true, index
		end
	end

	return false, count
end

-- Fills in place the fields of the step's state AntiEsp.aimPoints reads from a public state
function Reveals.adapt(into: Aimed, state: Tread.State)
	into.position = Engine.toVector(state.root)
	into.velocity = Engine.toVector(state.velocity)
	into.posture = state.posture
	into.mode = state.mode
end

--[[
    Tests an unsent target from a viewer's eye on both sets and refills each
    set's sighting with what it found: the body set at the points anti-ESP
    aims at for the pair with no look-ahead, and the hull set at its
    standing box, a hull sighting hull only while no body point is open
--]]

function Reveals.sight(body: Sighting, hull: Sighting, eye: Vector3, target: Tread.State, blocked: Blocked)
	local from: vector = Engine.toVector(eye)
	Reveals.adapt(AimTarget, target)

	-- A cast, since the step's state has fields aimPoints never reads
	local count: number = AntiEsp.aimPoints(from, AimTarget :: any, Ends)
	local bodyOpen: boolean, bodyPoint: number = Reveals.bodyVisible(from, Ends, count, blocked)

	local box: Tread.Box = target.standingBox
	local hullOpen: boolean, hullPoint: number = Reveals.visible(eye, box, blocked, INSET)
	local half: number = box.size.Y / 2 -- The box stands on the feet, its center half its height up

	local velocity: Vector3 = target.velocity
	local distance: number = (target.hullCenter - eye).Magnitude
	local speed: number = Vector3.new(velocity.X, 0, velocity.Z).Magnitude

	body.visible = bodyOpen
	body.distance = distance
	body.point = bodyPoint
	body.height = Ends[bodyPoint].y - AimTarget.position.y
	body.speed = speed

	hull.visible = hullOpen
	hull.distance = distance
	hull.point = hullPoint
	hull.height = half + (half - INSET) * POINTS[hullPoint].Y
	hull.speed = speed
	hull.hullOnly = not bodyOpen
end

-- A pair before its first tick
function Reveals.pair(): Pair
	return {
		unsentSince = nil,
		opening = nil,
		lenient = nil,
		strict = nil,
	}
end

-- A set's sighting before its first tick, which the harness refills for every pair
function Reveals.sighting(set: string): Sighting
	return {
		set = set,
		tick = 0,
		sent = false,
		visible = false,
		distance = 0,
		point = 0,
		height = 0,
		speed = 0,
		reason = "",
		hullOnly = false,
	}
end

-- An episode found under a reading, starting at the sighting given
local function begin(
	found: { Episode },
	reading: string,
	viewer: string,
	target: string,
	real: boolean,
	from: Sighting
): Episode
	local episode: Episode = {
		set = from.set,
		reading = reading,
		viewer = viewer,
		target = target,
		real = real,
		distance = from.distance,
		point = from.point,
		height = from.height,
		speed = from.speed,
		start = from.tick,
		length = 1,
		reason = from.reason,
		hullOnly = from.hullOnly,
		ended = nil,
		endReason = nil,
	}

	table.insert(found, episode)

	return episode
end

-- Marks the pair's open lenient episode, if any, with how it ended and the reason on the tick that ended it
local function close(pair: Pair, ended: string, seen: Sighting)
	local lenient: Episode? = pair.lenient
	if lenient then
		lenient.ended = ended
		lenient.endReason = seen.reason
	end
end

--[[
    Counts one tick of a pair into the episodes found, each maximal stretch
    once under each reading. Lenient: visible and unsent for more than the
    grace in a row. Strict: visible at a tick its unsent stretch began more
    than the grace before. A sent tick ends both, and an unseen one each run,
    the lenient episode it ends keeping how and the reason on that tick

    @ grace | relay intervals
--]]

function Reveals.track(
	pair: Pair,
	seen: Sighting,
	grace: number,
	found: { Episode },
	viewer: string,
	target: string,
	real: boolean
)
	local tick: number = seen.tick
	if seen.sent then
		close(pair, SENT, seen)
		pair.unsentSince = nil
		pair.opening = nil
		pair.lenient = nil
		pair.strict = nil

		return
	end

	local unsentSince: number = pair.unsentSince or tick
	pair.unsentSince = unsentSince

	if not seen.visible then
		close(pair, UNSEEN, seen)
		pair.opening = nil
		pair.lenient = nil
		pair.strict = nil

		return
	end

	-- A copy, since the harness refills one sighting for every pair
	local opening: Sighting = pair.opening or table.clone(seen)
	pair.opening = opening

	local run: number = tick - opening.tick + 1
	local lenient: Episode? = pair.lenient
	if lenient then
		lenient.length = run
	elseif run > grace then
		local opened: Episode = begin(found, "lenient", viewer, target, real, opening)
		opened.length = run
		pair.lenient = opened
	end

	local strict: Episode? = pair.strict
	if tick - unsentSince <= grace then
		pair.strict = nil
	elseif strict then
		strict.length += 1
	else
		pair.strict = begin(found, "strict", viewer, target, real, seen)
	end
end

--[[
    Whether a tick of one viewer and target's life needs anti-ESP's reason
    read into both sets' sightings: either is visible, so an episode may
    start on it, or either set's pair holds an open lenient one it may end
--]]

function Reveals.wantsReason(body: Pair, hull: Pair, bodySeen: Sighting, hullSeen: Sighting): boolean
	return bodySeen.visible or hullSeen.visible or body.lenient ~= nil or hull.lenient ~= nil
end

-- A marker's axis flattened onto the ground, as a unit vector
local function level(axis: Vector3): Vector3
	local flat: Vector3 = Vector3.new(axis.X, 0, axis.Z)
	if flat.Magnitude < LEVEL then
		error("A marker turned off level gives no horizontal axis to find its opening's along")
	end

	return flat.Unit
end

--[[
    Where an opening's pair stands. Its axis is the marker's horizontal
    axis whose shorter side, cast probe studs both ways, is the longer, and
    the viewer's side the roomier along it. The target's hull is centered at
    the marker's height just inside, and the viewer's eye at it, out to view
--]]

function Reveals.place(marker: CFrame, free: Free, sizes: Sizes): Placement
	local center: Vector3 = marker.Position
	local axis: Vector3 = Vector3.zero
	local widest: number = -math.huge

	for _, candidate: Vector3 in { level(marker.RightVector), level(marker.LookVector) } do
		local shorter: number = math.min(free(center, candidate * sizes.probe), free(center, -candidate * sizes.probe))
		if shorter > widest then
			axis = candidate
			widest = shorter
		end
	end

	local reach: number = sizes.view + sizes.radius + sizes.margin
	local normal: Vector3 = axis
	local room: number = free(center, axis * reach)
	local back: number = free(center, -axis * reach)
	if back > room then
		normal = -axis
		room = back
	end

	local out: number = math.min(sizes.view, room - sizes.radius - sizes.margin)

	return {
		normal = normal,
		target = center - normal * (sizes.radius + sizes.inside) - Vector3.new(0, sizes.standing / 2, 0),
		viewer = center + normal * out - Vector3.new(0, sizes.eye, 0),
	}
end

-- A character's slot and generation, which its handle keeps private
local function lifeOf(character: Tread.Character): (number, number)
	local inner: any = character
	return inner._slot, inner._generation
end

-- The value a share of the samples are at or under, by nearest rank, 0 for none. It sorts the list in place
local function percentile(samples: { number }, share: number): number
	if #samples == 0 then
		return 0
	end

	table.sort(samples)

	return samples[math.max(1, math.ceil(#samples * share))]
end

local function sum(samples: { number }): number
	local total: number = 0
	for _, value: number in samples do
		total += value
	end

	return total
end

--[[
    A point's plain name in its set: a body point by its configured name,
    and of the hull the center, or a corner by its height, then front or
    back along the facing, then its side
--]]

local function nameOf(set: string, index: number): string
	if set == BODY_SET then
		return BODY[index]
	elseif index == CENTER then
		return "center"
	end

	local share: Vector3 = POINTS[index]
	local height: string = share.Y > 0 and "top" or "bottom"
	local depth: string = share.Z < 0 and "front" or "back"
	local side: string = share.X < 0 and "left" or "right"

	return `{height} {depth} {side}`
end

--[[
    An episode's line, as each prints, naming its set and the point that
    opened it, for a hull episode whether a body point was open as it began,
    and ending with the target's speed across the ground
--]]

function Reveals.describe(episode: Episode): string
	local who: string = `{episode.viewer} saw {episode.target}`
	local measure: string = string.format("%.1f studs away for %d relay ticks", episode.distance, episode.length)
	local since: string = `from tick {episode.start}, anti-ESP's reason {episode.reason}`
	local name: string = nameOf(episode.set, episode.point)
	local opened: string = string.format("opened at point %d (%s, %.2f studs up)", episode.point, name, episode.height)
	local speed: string = string.format("horizontal speed %.1f studs/s", episode.speed)

	if episode.set == HULL_SET then
		local body: string = episode.hullOnly and HULL_ONLY or "a body point open too"
		opened = `{opened}, {body}`
	end

	return `G8 {episode.set} {episode.reading} late reveal: {who} {measure} {since}, {opened}, {speed}`
end

--[[
    One line of a window's late reveals by the point whose ray opened each,
    each set by its own points under each reading: the body set's by name,
    then the hull's center, its four top corners and its four bottom
    corners, each corner group with its total, headed by the name given
--]]

function Reveals.byPoint(episodes: { Episode }, name: string?): string
	local tallies: { [string]: { [string]: { number } } } = { [BODY_SET] = {}, [HULL_SET] = {} }
	for _, reading: string in READINGS do
		tallies[BODY_SET][reading] = table.create(#BODY, 0)
		tallies[HULL_SET][reading] = table.create(#POINTS, 0)
	end

	for _, episode: Episode in episodes do
		local tally: { number } = tallies[episode.set][episode.reading]
		tally[episode.point] += 1
	end

	local lines: { string } = {}
	for _, reading: string in READINGS do
		local tally: { number } = tallies[BODY_SET][reading]
		local points: { string } = {}

		for index: number, point: string in BODY do
			table.insert(points, `{point} {tally[index]}`)
		end

		table.insert(lines, `{BODY_SET} {reading} {table.concat(points, ", ")}`)
	end

	for _, reading: string in READINGS do
		local tally: { number } = tallies[HULL_SET][reading]
		local groups: { string } = { `{HULL_SET} {reading} center {tally[CENTER]}` }

		for _, up: number in LEVELS do
			local total: number = 0
			local corners: { string } = {}

			for index: number, share: Vector3 in POINTS do
				if share.Y == up then
					total += tally[index]
					table.insert(corners, `{nameOf(HULL_SET, index)} {tally[index]}`)
				end
			end

			local group: string = up > 0 and "top" or "bottom"
			table.insert(groups, `{group} corners {total} ({table.concat(corners, ", ")})`)
		end

		table.insert(lines, table.concat(groups, ", "))
	end

	return `{name or NAME} late reveals by the point that opened them: {table.concat(lines, SEPARATOR)}`
end

-- One ending's count with its reasons by name in parentheses, the parentheses left out at none
local function ending(label: string, count: number, names: { string }, reasons: { [string]: number }): string
	if count == 0 then
		return `{label} 0`
	end

	table.sort(names)

	local parts: { string } = {}
	for _, reason: string in names do
		table.insert(parts, `{reason} {reasons[reason]}`)
	end

	return `{label} {count} ({table.concat(parts, ", ")})`
end

--[[
    One group of the body set's lenient episodes in the line by distance,
    length and end: its count, then by length from the grace plus one to
    the longest, which counts every longer one too, then by how each ended
--]]

local function lenientGroup(label: string, episodes: { Episode }): string
	local lengths: { number } = table.create(LONGEST - GRACE, 0)
	local counts: { [string]: number } = { [SENT] = 0, [UNSEEN] = 0 }
	local names: { [string]: { string } } = { [SENT] = {}, [UNSEEN] = {} } -- Each ending's reasons as first seen
	local reasons: { [string]: { [string]: number } } = { [SENT] = {}, [UNSEEN] = {} }
	local unended: number = 0

	for _, episode: Episode in episodes do
		local bin: number = math.min(episode.length, LONGEST) - GRACE
		lengths[bin] += 1

		local ended: string? = episode.ended
		local reason: string? = episode.endReason
		if ended == nil or reason == nil then
			unended += 1
			continue
		end

		counts[ended] += 1

		local tally: { [string]: number } = reasons[ended]
		if tally[reason] == nil then
			tally[reason] = 0
			table.insert(names[ended], reason)
		end

		tally[reason] += 1
	end

	local bins: { string } = {}
	for index: number, count: number in lengths do
		local length: number = GRACE + index
		local named: string = length < LONGEST and `{length} ticks` or `{length} or more`
		table.insert(bins, `{named} {count}`)
	end

	local parts: { string } = {
		`{label} {#episodes}: {table.concat(bins, ", ")}`,
		ending(SENT, counts[SENT], names[SENT], reasons[SENT]),
		ending(UNSEEN, counts[UNSEEN], names[UNSEEN], reasons[UNSEEN]),
		`unended {unended}`,
	}

	return table.concat(parts, ", ")
end

--[[
    A window's line of the body set's lenient late reveals, which G8's line
    counts, near and far by their distance at their start against near,
    each by length and how it ended, then the p50 and p95 over the window's
    reads of the relay's budget's and anti-ESP's figures, headed by the name

    @ near | studs, anti-ESP's nearRadius
--]]

function Reveals.ends(episodes: { Episode }, near: number, samples: { [string]: { number } }, name: string?): string
	local nearby: { Episode } = {}
	local far: { Episode } = {}
	for _, episode: Episode in episodes do
		if episode.set ~= BODY_SET or episode.reading ~= "lenient" then
			continue
		end

		table.insert(episode.distance <= near and nearby or far, episode)
	end

	local figures: { string } = {}
	for _, figure: string in FIGURES do
		local values: { number } = samples[figure] or {}
		table.insert(figures, string.format("%s %.3f/%.3f", figure, percentile(values, P50), percentile(values, P95)))
	end

	local parts: { string } = {
		lenientGroup("near", nearby),
		lenientGroup("far", far),
		`near within {near} studs at its start`,
		`p50/p95 over the reads {table.concat(figures, ", ")}`,
	}

	return `{name or NAME} body lenient late reveals by distance, length and end: {table.concat(parts, SEPARATOR)}`
end

-- Late reveals a viewer-hour, a dash with no time watched
local function rate(count: number, hours: number): string
	if hours <= 0 then
		return "-"
	end

	return string.format("%.2f", count / hours)
end

-- Every group's count under each reading, each at zero
local function zeroCounts(): { [string]: { [string]: number } }
	local counts: { [string]: { [string]: number } } = {}
	for _, group: string in GROUPS do
		counts[group] = { lenient = 0, strict = 0 }
	end

	return counts
end

-- Counts an episode under its set, and under the hull-only group too when it is one
local function countInto(counts: { [string]: { [string]: number } }, episode: Episode)
	counts[episode.set][episode.reading] += 1

	if episode.hullOnly then
		counts[HULL_ONLY][episode.reading] += 1
	end
end

--[[
    The summary line's counts, each group's under each reading: the body
    set's first, which G8's line reads, then the hull set's and the
    hull-only reveals', each for every viewer, real players alone and every
    seed so far

    @ hours | the window's viewer-hours, realHours its real players' and pooledHours every seed's so far
--]]

function Reveals.counts(
	found: { Episode },
	pooled: { Episode },
	hours: number,
	realHours: number,
	pooledHours: number
): string
	local window: { [string]: { [string]: number } } = zeroCounts()
	local real: { [string]: { [string]: number } } = zeroCounts()
	local seeds: { [string]: { [string]: number } } = zeroCounts()

	for _, episode: Episode in found do
		countInto(window, episode)

		if episode.real then
			countInto(real, episode)
		end
	end

	for _, episode: Episode in pooled do
		countInto(seeds, episode)
	end

	local parts: { string } = {}
	for _, group: string in GROUPS do
		local all: { [string]: number } = window[group]
		local players: { [string]: number } = real[group]
		local every: { [string]: number } = seeds[group]

		local lenient: string = `lenient {all.lenient} ({rate(all.lenient, hours)} a viewer-hour)`
		local strict: string = `strict {all.strict} ({rate(all.strict, hours)} a viewer-hour)`
		local realLenient: string = `lenient {players.lenient} ({rate(players.lenient, realHours)})`
		local realStrict: string = `strict {players.strict} ({rate(players.strict, realHours)})`
		local pooledLenient: string = `lenient {rate(every.lenient, pooledHours)}`
		local pooledStrict: string = `strict {rate(every.strict, pooledHours)}`

		table.insert(parts, `{group} {lenient}, {strict}`)
		table.insert(parts, `real players alone {group} {realLenient}, {realStrict} a viewer-hour`)
		table.insert(parts, `every seed so far {group} {pooledLenient}, {pooledStrict} a viewer-hour`)
	end

	return table.concat(parts, SEPARATOR)
end

-- Studs across the ground between two points given by their X and Z
local function across(x: number, z: number, toX: number, toZ: number): number
	local dx: number = x - toX
	local dz: number = z - toZ

	return math.sqrt(dx * dx + dz * dz)
end

-- The ring's entry holding a relay tick, nil before that tick is stamped and once the ring has gone past it
local function stampOf(ring: { Stamp }, tick: number): Stamp?
	local stamp: Stamp = ring[tick % #ring + 1]
	return stamp.tick == tick and stamp or nil
end

-- A character's root across the ground lerped a share of the way between two ticks, and whether both held it
local function rootAt(from: Stamp, to: Stamp, id: number, share: number): (boolean, number, number)
	local fromX: number?, fromZ: number? = from.x[id], from.z[id]
	local toX: number?, toZ: number? = to.x[id], to.z[id]
	if fromX == nil or fromZ == nil or toX == nil or toZ == nil then
		return false, 0, 0
	end

	return true, Math.lerp(fromX, toX, share), Math.lerp(fromZ, toZ, share)
end

--[[
    A window's reveal timing before its first tick, its ring made at its
    full size: near reveals and samples within near studs, a relay tick
    interval seconds long, and the always-sent samples kept given baseline
--]]

function Reveals.timing(near: number, interval: number, baseline: boolean): Timing
	local ring: { Stamp } = {}
	for index: number = 1, RING do
		ring[index] = { tick = NO_TICK, at = 0, shared = 0, sentAt = 0, sentShared = 0, x = {}, z = {} }
	end

	return {
		window = 0,
		players = 0,
		near = near,
		interval = interval,
		baseline = baseline,
		ring = ring,
		newest = NO_TICK,
		reveals = {},
		samples = {},
		lo = -math.huge,
		ups = 0,
		hi = math.huge,
		downs = 0,
		past = 0,
		waiting = {},
	}
end

-- A real player's timing before its first tick, over the hold its watch keeps
function Reveals.viewing(held: Held): Viewing
	return { held = held, pairs = {}, pending = {} }
end

-- Whether a server time is at or past the ring's newest tick, so no tick it holds yet has one after it
local function pastNewest(timing: Timing, shared: number): boolean
	local newest: Stamp? = stampOf(timing.ring, timing.newest)
	if timing.newest == NO_TICK or newest == nil then
		return true
	end

	return shared >= newest.shared
end

--[[
    Meets a Drawn report's reveal with the ring at its draw, unless the draw
    is at or past the newest tick, and gives whether it did: the server's
    root lerped there, or past the ring when no ticks it holds bracket it
--]]

local function meetDraw(timing: Timing, reveal: Reveal): boolean
	if pastNewest(timing, reveal.drawn) then
		return false
	end

	local held: boolean, x: number, z: number = Reveals.atShared(timing.ring, reveal.id, reveal.drawn)
	if held then
		reveal.drawX = x
		reveal.drawZ = z
	else
		timing.past += 1
	end

	return true
end

--[[
    Meets a Steady sample with the ring at its render time and its draw,
    unless either is at or past the newest tick, and gives whether it did:
    kept, near or far by its pair's newest tick, or past the ring when no
    ticks it holds bracket both
--]]

local function meetSample(timing: Timing, viewing: Viewing, report: Report, id: number): boolean
	if pastNewest(timing, report.drawn) or Sequence.difference(math.floor(report.render), timing.newest) >= 0 then
		return false
	end

	local rendered: boolean, shared: number, renderX: number, renderZ: number =
		Reveals.atRender(timing, id, report.render)
	local held: boolean, drawX: number, drawZ: number = Reveals.atShared(timing.ring, id, report.drawn)
	if not rendered or not held then
		timing.past += 1
		return true
	end

	local timed: Timed? = viewing.pairs[id]
	table.insert(timing.samples, {
		near = timed ~= nil and timed.distance <= timing.near,
		lag = (report.drawn - shared) * MILLISECONDS,
		fromRender = across(report.x, report.z, renderX, renderZ),
		atDraw = across(report.x, report.z, drawX, drawZ),
	})

	return true
end

-- Meets each waiting report the ring now holds a tick after, and keeps the rest waiting in the order heard
local function settle(timing: Timing)
	local waiting: { Waiting } = timing.waiting
	local index: number = 1
	while index <= #waiting do
		local entry: Waiting = waiting[index]
		local reveal: Reveal? = entry.reveal
		local met: boolean = false
		if reveal then
			met = meetDraw(timing, reveal)
		else
			met = meetSample(timing, entry.viewing, entry.report, entry.id)
		end

		if met then
			table.remove(waiting, index)
		else
			index += 1
		end
	end
end

--[[
    Stamps a relay tick into the ring over its oldest entry, with the clocks
    at the PreSimulation of the frame that ran it and at its first sink, its
    roots cleared for the tick's looks to fill, and gives the entry. Each
    waiting report is met first, while the newest tick's roots are all in
--]]

function Reveals.stamp(
	timing: Timing,
	tick: number,
	at: number,
	shared: number,
	sentAt: number,
	sentShared: number
): Stamp
	settle(timing)

	local stamp: Stamp = timing.ring[tick % #timing.ring + 1]
	stamp.tick = tick
	stamp.at = at
	stamp.shared = shared
	stamp.sentAt = sentAt
	stamp.sentShared = sentShared
	table.clear(stamp.x)
	table.clear(stamp.z)
	timing.newest = tick

	return stamp
end

--[[
    Whether a sent tick of a real player's pair takes the timing's own body
    test: the tick of its reveal, with no run of visible ticks before it,
    or a later sent tick while that reveal still seeks the target
--]]

function Reveals.seeks(viewing: Viewing, id: number, sent: boolean): boolean
	local timed: Timed? = viewing.pairs[id]
	if not sent or timed == nil then
		return false
	elseif timed.sent == false then
		return timed.since == nil
	end

	return timed.reveal ~= nil
end

-- A pair's timing before its first tick
local function timedPair(): Timed
	return {
		sent = nil,
		distance = 0,
		since = nil,
		sinceAt = 0,
		sinceShared = 0,
		sinceX = 0,
		sinceZ = 0,
		cleared = nil,
		clearedAt = 0,
		clearedReason = "",
		reveal = nil,
	}
end

-- Marks a reveal seen on a tick, with that tick's frame's clocks and the target's root across the ground on it
local function sawAt(reveal: Reveal, tick: number, at: number, shared: number, x: number, z: number)
	reveal.seen = tick
	reveal.seenAt = at
	reveal.seenShared = shared
	reveal.seenX = x
	reveal.seenZ = z
	reveal.seeking = 0
end

--[[
    A reveal on a stamped tick: seen at the start of the pair's open run of
    visible ticks before it, or on its own tick when the test there found
    the target, or else seeking it, and waiting on its slot for the report
    in place of any older reveal of the slot, which stays unreported
--]]

local function revealed(
	timing: Timing,
	viewing: Viewing,
	timed: Timed,
	stamp: Stamp,
	slot: number,
	id: number,
	visible: boolean,
	reason: string,
	x: number,
	z: number
)
	local cleared: number? = timed.cleared
	local reveal: Reveal = {
		slot = slot,
		id = id,
		tick = stamp.tick,
		sentAt = stamp.sentAt,
		sentShared = stamp.sentShared,
		distance = timed.distance,
		cleared = cleared or stamp.tick,
		clearedAt = cleared and timed.clearedAt or stamp.at,
		reason = cleared and timed.clearedReason or reason,
		seen = nil,
		seenAt = 0,
		seenShared = 0,
		seenX = 0,
		seenZ = 0,
		seeking = 0,
		report = nil,
		arrived = 0,
		drawn = 0,
		waited = 0,
		render = 0,
		x = 0,
		z = 0,
		drawX = nil,
		drawZ = nil,
	}

	local since: number? = timed.since
	if since then
		sawAt(reveal, since, timed.sinceAt, timed.sinceShared, timed.sinceX, timed.sinceZ)
	elseif visible then
		sawAt(reveal, stamp.tick, stamp.at, stamp.shared, x, z)
	else
		reveal.seeking = AHEAD
		timed.reveal = reveal
	end

	timed.since = nil
	viewing.pending[slot] = reveal
	table.insert(timing.reveals, reveal)
end

--[[
    Times one stamped relay tick of a real player's pair with a target's
    life, given anti-ESP's reason on it and whether the target was visible:
    the exact test's verdict on an unsent tick, the timing's own on a tick
    Reveals.seeks gave true for, and false on any other. An unsent tick
    after a sent one is a hide, ending the seeking of the pair's reveal, a
    sent tick after an unsent one a reveal, and each later sent tick tests
    on for that reveal until it is seen or ahead of them have passed

    @ x, z | the target's root across the ground on the tick
    @ distance | studs root to root on the tick
--]]

function Reveals.timeTick(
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
)
	local timed: Timed = viewing.pairs[id] or timedPair()
	viewing.pairs[id] = timed
	timed.distance = distance

	local tick: number = stamp.tick
	if reason == "Hidden" or reason == "Untested" then
		timed.cleared = nil
	elseif timed.cleared == nil and (reason == "Clear" or reason == "FailOpen") then
		timed.cleared = tick
		timed.clearedAt = stamp.at
		timed.clearedReason = reason
	end

	local was: boolean? = timed.sent
	timed.sent = sent

	local seeking: Reveal? = timed.reveal
	if not sent then
		-- A hide ends its reveal's seeking, so no later sighting is taken for it
		if seeking then
			seeking.seeking = 0
			timed.reveal = nil
		end

		if not visible then
			timed.since = nil
		elseif timed.since == nil then
			timed.since = tick
			timed.sinceAt = stamp.at
			timed.sinceShared = stamp.shared
			timed.sinceX = x
			timed.sinceZ = z
		end
	elseif was == false then
		revealed(timing, viewing, timed, stamp, slot, id, visible, reason, x, z)
	elseif seeking and visible then
		sawAt(seeking, tick, stamp.at, stamp.shared, x, z)
		timed.reveal = nil
	elseif seeking then
		seeking.seeking -= 1
		if seeking.seeking == 0 then
			timed.reveal = nil
		end
	end
end

--[[
    A character's root across the ground at a server time, lerped between
    the two ticks in a row of the ring whose frames' clocks hold it, and
    whether the ring held it, which it doesn't past its ends
--]]

function Reveals.atShared(ring: { Stamp }, id: number, shared: number): (boolean, number, number)
	for _, from: Stamp in ring do
		local to: Stamp? = stampOf(ring, from.tick + 1)
		if from.tick ~= NO_TICK and to and from.shared <= shared and shared < to.shared then
			return rootAt(from, to, id, (shared - from.shared) / (to.shared - from.shared))
		end
	end

	return false, 0, 0
end

--[[
    The server's clock and a character's root across the ground at a render
    time, in relay ticks by the low 16 bits a block carries, met with the
    ring's newest tick across the wrap and lerped between its whole tick and
    the next, and whether the ring held both
--]]

function Reveals.atRender(timing: Timing, id: number, render: number): (boolean, number, number, number)
	local whole: number = math.floor(render)
	local tick: number = timing.newest + Sequence.difference(whole, timing.newest)
	local from: Stamp? = stampOf(timing.ring, tick)
	local to: Stamp? = stampOf(timing.ring, tick + 1)
	if from == nil or to == nil then
		return false, 0, 0, 0
	end

	local share: number = render - whole
	local held: boolean, x: number, z: number = rootAt(from, to, id, share)

	return held, Math.lerp(from.shared, to.shared, share), x, z
end

--[[
    A Steady report sampled against the ring, or waiting for a tick after
    it, unless the baseline is left out, its slot isn't held or it is a
    teammate
--]]

local function sample(timing: Timing, viewing: Viewing, report: Report, reason: string?)
	local generation: number? = viewing.held[report.slot]
	if not timing.baseline or generation == nil or reason == "Teammate" then
		return
	end

	local id: number = report.slot + generation * SLOT_IDS
	if not meetSample(timing, viewing, report, id) then
		table.insert(timing.waiting, { reveal = nil, viewing = viewing, report = report, id = id })
	end
end

--[[
    Hears a real player's report into the window's timing. One of another
    window is dropped; each other bounds the clock offset from below by its
    send against its arrival; a Drawn or Undrawn one closes its slot's
    reveal waiting and bounds the offset from above by that reveal's trip,
    a Drawn one also met with the ring at its draw; and a Steady one is
    sampled against the ring. A draw or render time at or past the ring's
    newest tick waits for a later tick's stamp

    @ received | the server's GetServerTimeNow as the report is heard
    @ reason | anti-ESP's reason for the slot, read for a Steady report of a held slot
--]]

function Reveals.heard(timing: Timing, viewing: Viewing, report: Report, received: number, reason: string?)
	if report.window ~= timing.window then
		return
	end

	timing.lo = math.max(timing.lo, report.sent - received)
	timing.ups += 1

	if report.kind == "Steady" then
		sample(timing, viewing, report, reason)
		return
	end

	local reveal: Reveal? = viewing.pending[report.slot]
	if reveal == nil then
		return
	end

	viewing.pending[report.slot] = nil
	reveal.report = report.kind
	reveal.arrived = report.arrived
	reveal.drawn = report.drawn
	reveal.waited = report.waited
	reveal.render = report.render
	reveal.x = report.x
	reveal.z = report.z

	timing.hi = math.min(timing.hi, report.arrived - reveal.sentShared)
	timing.downs += 1

	if report.kind == "Drawn" and not meetDraw(timing, reveal) then
		table.insert(timing.waiting, { reveal = reveal, viewing = viewing, report = report, id = reveal.id })
	end
end

--[[
    A timed reveal's legs in ms: seen to verdict, verdict to send, send to
    arrival, arrival to draw, seen to draw end to end, and its first drawn
    pose's render time against the tick it was seen, met across the wrap;
    and in studs its rig against the server's root on that tick and at the
    draw, nil past the ring or while its report waits

    @ interval | seconds a relay tick
--]]

function Reveals.legs(reveal: Reveal, interval: number): Legs
	local seen: number? = reveal.seen
	if seen == nil then
		error("A reveal never seen has no legs")
	end

	local drawX: number?, drawZ: number? = reveal.drawX, reveal.drawZ
	local atDraw: number? = nil
	if drawX and drawZ then
		atDraw = across(reveal.x, reveal.z, drawX, drawZ)
	end

	return {
		verdict = (reveal.clearedAt - reveal.seenAt) * MILLISECONDS,
		send = (reveal.sentAt - reveal.clearedAt) * MILLISECONDS,
		arrival = (reveal.arrived - reveal.sentShared) * MILLISECONDS,
		draw = reveal.waited * MILLISECONDS,
		total = (reveal.drawn - reveal.seenShared) * MILLISECONDS,
		late = Sequence.difference(reveal.render, seen) * interval * MILLISECONDS,
		fromSeen = across(reveal.x, reveal.z, reveal.seenX, reveal.seenZ),
		atDraw = atDraw,
	}
end

-- A figure in whole ms
local function ms(value: number): string
	return string.format("%d", math.round(value))
end

-- A distance in studs to a tenth
local function studs(value: number): string
	return string.format("%.1f", value)
end

-- A figure's p50, p95 and max by nearest rank, each written as given, -/-/- for none. It sorts the list in place
local function triple(values: { number }, write: (value: number) -> string): string
	if #values == 0 then
		return "-/-/-"
	end

	local p50: string = write(percentile(values, P50))
	local p95: string = write(percentile(values, P95))

	return `{p50}/{p95}/{write(percentile(values, WORST))}`
end

--[[
    One group of the timing line's reveals: its count with each reason it
    was cleared under, its count by status, then the p50, p95 and max of
    each timed one's legs in ms and of its rig's distances in studs
--]]

local function revealGroup(label: string, reveals: { Reveal }, interval: number): string
	local names: { string } = {} -- Each reason as first seen
	local reasons: { [string]: number } = {}
	local timed: number, unseen: number, undrawn: number, unreported: number = 0, 0, 0, 0

	local verdict: { number } = {}
	local send: { number } = {}
	local arrival: { number } = {}
	local draw: { number } = {}
	local total: { number } = {}
	local late: { number } = {}
	local fromSeen: { number } = {}
	local atDraw: { number } = {}

	for _, reveal: Reveal in reveals do
		if reasons[reveal.reason] == nil then
			reasons[reveal.reason] = 0
			table.insert(names, reveal.reason)
		end

		reasons[reveal.reason] += 1

		if reveal.seen == nil then
			unseen += 1
		elseif reveal.report == nil then
			unreported += 1
		elseif reveal.report ~= "Drawn" then
			undrawn += 1
		else
			timed += 1

			local legs: Legs = Reveals.legs(reveal, interval)
			table.insert(verdict, legs.verdict)
			table.insert(send, legs.send)
			table.insert(arrival, legs.arrival)
			table.insert(draw, legs.draw)
			table.insert(total, legs.total)
			table.insert(late, legs.late)
			table.insert(fromSeen, legs.fromSeen)

			local drawnAt: number? = legs.atDraw
			if drawnAt then
				table.insert(atDraw, drawnAt)
			end
		end
	end

	local statuses: string = `{timed} timed, {unseen} never seen, {undrawn} undrawn, {unreported} unreported`
	local figures: { string } = {
		`ms p50/p95/max seen to verdict {triple(verdict, ms)}`,
		`verdict to send {triple(send, ms)}`,
		`send to arrival {triple(arrival, ms)}`,
		`arrival to draw {triple(draw, ms)}`,
		`seen to draw {triple(total, ms)}`,
		`on-screen late {triple(late, ms)}`,
		`studs p50/p95/max from seen {triple(fromSeen, studs)}`,
		`from server at draw {triple(atDraw, studs)}`,
	}

	return `{ending(label, #reveals, names, reasons)}: {statuses}: {table.concat(figures, ", ")}`
end

-- One group of the always-sent samples: its count, then the p50, p95 and max of each figure
local function sampleGroup(label: string, samples: { Sample }): string
	local lag: { number } = {}
	local fromRender: { number } = {}
	local atDraw: { number } = {}
	for _, sampled: Sample in samples do
		table.insert(lag, sampled.lag)
		table.insert(fromRender, sampled.fromRender)
		table.insert(atDraw, sampled.atDraw)
	end

	local figures: { string } = {
		`ms lag {triple(lag, ms)}`,
		`studs from render tick {triple(fromRender, studs)}`,
		`from server at draw {triple(atDraw, studs)}`,
	}

	return `always sent {label} {#samples}: {table.concat(figures, ", ")}`
end

--[[
    The window's reveal timing line: its reveals near and far of the radius
    root to root as each was sent, then, with the baseline kept, the
    always-sent samples near and far, then the clock offset's bracket, the
    timed legs' p95 gap from their end to end figure and what never got its
    figure, past the ring or still waiting for a tick after it, headed by
    the name given
--]]

function Reveals.timingLine(timing: Timing, name: string?): string
	local nearby: { Reveal } = {}
	local far: { Reveal } = {}
	local gaps: { number } = {} -- Each timed reveal's legs summed against its end to end figure
	for _, reveal: Reveal in timing.reveals do
		table.insert(reveal.distance <= timing.near and nearby or far, reveal)

		if reveal.seen ~= nil and reveal.report == "Drawn" then
			local legs: Legs = Reveals.legs(reveal, timing.interval)
			table.insert(gaps, math.abs(legs.total - legs.verdict - legs.send - legs.arrival - legs.draw))
		end
	end

	local parts: { string } = {
		revealGroup("near", nearby, timing.interval),
		revealGroup("far", far, timing.interval),
	}

	if timing.baseline then
		local nearSamples: { Sample } = {}
		local farSamples: { Sample } = {}
		for _, sampled: Sample in timing.samples do
			table.insert(sampled.near and nearSamples or farSamples, sampled)
		end

		table.insert(parts, sampleGroup("near", nearSamples))
		table.insert(parts, sampleGroup("far", farSamples))
	end

	local lo: string = timing.ups > 0 and ms(timing.lo * MILLISECONDS) or "-"
	local hi: string = timing.downs > 0 and ms(timing.hi * MILLISECONDS) or "-"
	local crossed: string = (timing.ups > 0 and timing.downs > 0 and timing.lo > timing.hi) and " crossed" or ""
	local gap: string = #gaps > 0 and ms(percentile(gaps, P95)) or "-"
	local offset: string = `clock offset ms {lo} to {hi}{crossed} from {timing.ups} up and {timing.downs} down`

	local past: number = timing.past + #timing.waiting
	table.insert(parts, `{offset}, legs against seen to draw ms p95 {gap}, {past} past the ring`)
	table.insert(parts, `near within {timing.near} studs at the reveal`)

	return `{name or NAME} reveal timing, real players {timing.players}: {table.concat(parts, SEPARATOR)}`
end

-- Whether the body set's test, at the points anti-ESP aims at with no look-ahead, finds a ray from an eye open
local function bodyOpen(eye: Vector3, target: Tread.State, blocked: Blocked): boolean
	local from: vector = Engine.toVector(eye)
	Reveals.adapt(AimTarget, target)

	-- A cast, since the step's state has fields aimPoints never reads
	local count: number = AntiEsp.aimPoints(from, AimTarget :: any, Ends)
	local open: boolean = Reveals.bodyVisible(from, Ends, count, blocked)

	return open
end

--[[
    One relay tick of an observed viewer: each enemy player within
    relevancy it isn't sent tested on both sets from its cleared eye and
    tracked into the episodes found. For a real player each enemy's root is
    kept in the tick's stamp and its pair timed, a sent tick taking the
    timing's own body test while a reveal seeks, which no sighting holds.
    On every CHECK-th relay tick its sent set is checked against the relay's
--]]

function Reveals.look(looking: Looking, watch: Watch, tick: number)
	local viewer: Tread.Character? = watch.character()
	if not viewer then
		return
	end

	local read: boolean, state: any = pcall(viewer.getState, viewer)
	if not read then
		return
	end

	local eye: Vector3 = state.eye
	local root: Vector3 = state.root
	local bodySeen: Sighting = looking.body
	local hullSeen: Sighting = looking.hull
	local blocked: Blocked = looking.blocked
	local found: { Episode } = looking.found

	-- A bot's is nil, so the timing reads and tests nothing for it
	local viewing: Viewing? = watch.viewing
	local stamp: Stamp? = nil
	if viewing then
		stamp = stampOf(looking.timing.ring, tick)
	end

	-- On every CHECK-th relay tick each sent reading is checked against the relay's, the viewer's set counted once
	local checking: boolean = tick % CHECK == 0
	local apart: boolean = false

	for _, target: Tread.Target in looking.targets do
		-- NPCs are always sent and sleepers are G9's; only a character has a player
		local owner: any = (target :: any).player
		if target == viewer or owner == nil then
			continue
		end

		local character: Tread.Character = target :: Tread.Character
		local slot: number, generation: number = lifeOf(character)
		local id: number = slot + generation * SLOT_IDS
		local targetState: Tread.State = character:getState()
		local targetRoot: Vector3 = targetState.root
		local distance: number = (targetRoot - root).Magnitude

		if viewing and stamp then
			stamp.x[id] = targetRoot.X
			stamp.z[id] = targetRoot.Z
		end

		if distance > looking.enter then
			watch.bodies[id] = nil
			watch.hulls[id] = nil

			if viewing then
				viewing.pairs[id] = nil
			end

			continue
		end

		local body: Pair = watch.bodies[id] or Reveals.pair()
		local hull: Pair = watch.hulls[id] or Reveals.pair()
		watch.bodies[id] = body
		watch.hulls[id] = hull

		local sent: boolean = watch.held[slot] == generation
		if checking and sent ~= looking.isSent(watch.key, slot) then
			apart = true
		end

		bodySeen.tick = tick
		bodySeen.sent = sent
		bodySeen.visible = false
		hullSeen.tick = tick
		hullSeen.sent = sent
		hullSeen.visible = false

		if not sent then
			Reveals.sight(bodySeen, hullSeen, eye, targetState, blocked)
		end

		-- After the sight test, on sent ticks too, so a tick that ends a lenient episode carries its reason
		if Reveals.wantsReason(body, hull, bodySeen, hullSeen) then
			local reason: string = looking.reason(watch.key, slot)
			bodySeen.reason = reason
			hullSeen.reason = reason
		end

		Reveals.track(body, bodySeen, GRACE, found, watch.name, owner.Name, watch.real)
		Reveals.track(hull, hullSeen, GRACE, found, watch.name, owner.Name, watch.real)

		if viewing and stamp then
			-- The exact test's verdict on an unsent tick, or on a sent one the timing's own while a reveal seeks
			local visible: boolean = bodySeen.visible
			if Reveals.seeks(viewing, id, sent) then
				visible = bodyOpen(eye, targetState, blocked)
			end

			local reason: string = looking.reason(watch.key, slot)
			local x: number, z: number = targetRoot.X, targetRoot.Z
			Reveals.timeTick(looking.timing, viewing, stamp, slot, id, sent, visible, reason, x, z, distance)
		end
	end

	if checking then
		looking.checked += 1
		if apart then
			looking.apart += 1
		end
	end
end

--[[
    The G8 load's probe: from its start every real player with a character
    and the first bots of the configured group are observed, each tick's
    unsent enemies within relevancy tested on both sets, and its stop
    prints every episode, a line of them by the point that opened each, one
    by distance, length and end, and the real players' reveal timing, its
    always-sent samples left out given baseline false, and gives each set's
    rates, anti-ESP's frame cost, the harness's own and how many sent sets
    stood apart from the relay's, its lines headed by the name given. Each
    viewer's hold is seeded in its sink's first call. Totals pool across
    the seeds it is started for
--]]

function Reveals.probe(name: string?, baseline: boolean?): Probe
	-- Required here, so this module's pure parts load without the dev game, as its cases load them
	local Game: any = require(ServerScriptService.Server.Game)
	local Network = require(ReplicatedStorage.Shared.Network.Server)
	local RunService: RunService = game:GetService("RunService")

	local named: string = name or NAME
	local kept: boolean = baseline ~= false
	local server: Tread.Server, shared: Tread.Shared, settings: Tread.ServerSettings = Game.get()
	local near: number = settings.antiEsp.nearRadius
	local interval: number = 1 / shared.rates.relay

	local watches: { Watch } = {}
	local viewings: { [Key]: Viewing } = {} -- Each real player's timing, by its key
	local looking: Looking = {
		targets = {},
		blocked = Engine.occlusion(settings.antiEsp.include),
		enter = settings.relevancy.enter,
		found = {},
		body = Reveals.sighting(BODY_SET),
		hull = Reveals.sighting(HULL_SET),
		reason = AntiEsp.reason,
		isSent = Relay.isSent,
		timing = Reveals.timing(near, interval, kept),
		checked = 0,
		apart = 0,
	}

	local began: number = 0
	local cost: number = 0 -- Seconds the sinks took
	local ticks: number = 0 -- Relay ticks they ran on
	local lastTick: number? = nil
	local framedAt: number? = nil -- os.clock at the newest PreSimulation, nil before the window's first
	local framedShared: number = 0 -- GetServerTimeNow then
	local framing: RBXScriptConnection? = nil

	-- Pooled across the seeds
	local pooledFound: { Episode } = {}
	local pooledHours: number = 0

	-- A real player's report, heard inside Volt's receive loop, which counts a yield as a failure, so it never yields
	local function hear(
		key: Key,
		window: number,
		kind: string,
		slot: number,
		sent: number,
		arrived: number,
		drawn: number,
		waited: number,
		render: number,
		x: number,
		z: number
	)
		local received: number = Workspace:GetServerTimeNow()
		local viewing: Viewing? = viewings[key]
		if viewing == nil then
			return
		end

		-- Read only for a held slot, so the reason is asked about one of the slot table's slots
		local reason: string? = nil
		if kind == "Steady" and viewing.held[slot] ~= nil then
			reason = AntiEsp.reason(key, slot)
		end

		local report: Report = {
			window = window,
			kind = kind,
			slot = slot,
			sent = sent,
			arrived = arrived,
			drawn = drawn,
			waited = waited,
			render = render,
			x = x,
			z = z,
		}

		Reveals.heard(looking.timing, viewing, report, received, reason)
	end

	-- Whether a real player still in has a reveal waiting for its report
	local function owed(): boolean
		for key: Key, viewing: Viewing in viewings do
			-- Only a real player's watch has a timing
			local player: Player = key :: Player
			if player.Parent ~= nil and next(viewing.pending) ~= nil then
				return true
			end
		end

		return false
	end

	local function watch(key: Key, viewerName: string, real: boolean, character: () -> Tread.Character?)
		local entry: Watch = Reveals.watcher(key, viewerName, real, character, function (): { [string]: any }
			return Tread.decode(VERSION, "keyframe", server:keyframe(key))
		end)

		local viewing: Viewing? = entry.viewing
		if viewing then
			viewings[key] = viewing
		end

		-- Disconnected at stop, or by the taps when the viewer leaves
		entry.stop = server:observe(key, function (tick: number, data: buffer)
			local started: number = os.clock()
			if tick ~= lastTick then
				lastTick = tick
				ticks += 1
				looking.targets = server:getAll()

				-- The first sink of a relay tick runs just after the flush that sent its blocks, or with a round out on the
				-- workers after the finish's, a Heartbeat past the dispatch's flush that sent an in-process view's
				local at: number? = framedAt
				if at and next(viewings) ~= nil then
					Reveals.stamp(looking.timing, tick, at, framedShared, started, Workspace:GetServerTimeNow())
				end
			end

			Reveals.take(entry, Tread.decode(VERSION, "tap", data))
			Reveals.look(looking, entry, tick)
			cost += os.clock() - started
		end)

		table.insert(watches, entry)
	end

	local function start(entries: { any })
		table.clear(watches)
		table.clear(viewings)
		table.clear(looking.found)
		looking.checked = 0
		looking.apart = 0
		cost = 0
		ticks = 0
		lastTick = nil
		framedAt = nil
		began = os.clock()

		local timing: Timing = Reveals.timing(near, interval, kept)
		looking.timing = timing

		for _, player: Player in Players:GetPlayers() do
			if Game.characterOf(player) then
				timing.players += 1
				watch(player, player.Name, true, function (): Tread.Character?
					return Game.characterOf(player)
				end)
			end
		end

		local taken: number = 0
		for _, entry: any in entries do
			if taken >= VIEWERS then
				break
			elseif entry.group == GROUP then
				taken += 1

				local character: Tread.Character = entry.character
				watch(entry.volt, entry.volt.Name, false, function (): Tread.Character?
					return character
				end)
			end
		end

		-- A probe that never stopped holds the one listener the event takes, which this window takes over
		local listening: (() -> ())? = Listening
		if listening then
			listening()
		end

		local stamping: RBXScriptConnection? = framing
		if stamping then
			stamping:Disconnect()
		end

		Window = Window % WINDOWS + 1
		timing.window = Window

		-- Bound for the window, and each report queued since the last one carries a window number this drops
		Network.rate(EVENT, PER_SECOND, BURST)
		Listening = Network.revealDrawn.on(hear)
		framing = RunService.PreSimulation:Connect(function ()
			framedAt = os.clock()
			framedShared = Workspace:GetServerTimeNow()
		end)

		Workspace:SetAttribute(ATTRIBUTE, Window)
	end

	local function stop(samples: { [string]: { number } }): string
		for _, entry: Watch in watches do
			entry.stop()
		end

		local seconds: number = os.clock() - began
		local stamping: RBXScriptConnection? = framing
		if stamping then
			stamping:Disconnect()
			framing = nil
		end

		-- Each report owed leaves its client within its own wait of the window's close, so this waits its deadline at
		-- most, and the timing line counts each reveal whose report never came as unreported. The sinks are gone, so no
		-- tick is stamped after the last, and the line counts each report still waiting for one as past the ring
		Workspace:SetAttribute(ATTRIBUTE, nil)
		local deadline: number = os.clock() + WAIT
		while owed() and os.clock() < deadline do
			RunService.Heartbeat:Wait()
		end

		local listening: (() -> ())? = Listening
		if listening then
			listening()
			Listening = nil
		end

		local found: { Episode } = looking.found
		local real: number = 0
		for _, entry: Watch in watches do
			if entry.real then
				real += 1
			end
		end

		local viewerHours: number = #watches * seconds / SECONDS_PER_HOUR
		local realHours: number = real * seconds / SECONDS_PER_HOUR
		pooledHours += viewerHours

		for _, episode: Episode in found do
			print(Reveals.describe(episode))
			table.insert(pooledFound, episode)
		end

		print(Reveals.byPoint(found, named))
		print(Reveals.ends(found, near, samples, named))
		print(Reveals.timingLine(looking.timing, named))

		local p95s: { number } = samples.antiEspP95Ms or {}
		local worst: number = percentile(p95s, WORST)
		local frameCost: string =
			string.format("antiEsp p95 reads p95 %.3f ms, worst %.3f ms", percentile(p95s, P95), worst)
		local failOpens: string = `{sum(samples.antiEspFailOpens or {})} fail-opens`
		local harness: string =
			string.format("harness %.3f ms a relay tick", ticks > 0 and cost * MILLISECONDS / ticks or 0)

		local watched: string =
			string.format("%d viewers (%d real) over %.2f viewer-hours", #watches, real, viewerHours)

		local parts: { string } = {
			watched,
			Reveals.counts(found, pooledFound, viewerHours, realHours, pooledHours),
			frameCost,
			failOpens,
			harness,
			`sent set {looking.apart} of {looking.checked} apart`,
		}

		return `{named}: {table.concat(parts, SEPARATOR)}`
	end

	return { start = start, stop = stop }
end

-- Every marker part under the configured folders, by full name, and the folders that are missing
local function markers(): ({ BasePart }, { string })
	local found: { BasePart } = {}
	local missing: { string } = {}

	for _, path: { string } in FOLDERS do
		local current: Instance? = Workspace
		for _, name: string in path do
			current = current and current:FindFirstChild(name)
		end

		if not current then
			table.insert(missing, `Workspace.{table.concat(path, ".")}`)
			continue
		end

		for _, descendant: Instance in current:GetDescendants() do
			if descendant:IsA("BasePart") then
				table.insert(found, descendant)
			end
		end
	end

	table.sort(found, function (a: BasePart, b: BasePart): boolean
		return a:GetFullName() < b:GetFullName()
	end)

	return found, missing
end

-- A platform a bot stands on, its top at the feet given
local function platform(feet: Vector3, parent: Instance)
	local part: Part = Instance.new("Part")
	part.Name = "Platform"
	part.Anchored = true
	part.CanCollide = true
	part.CanQuery = true
	part.CanTouch = false
	part.Size = PLATFORM
	part.CFrame = CFrame.new(feet - Vector3.new(0, PLATFORM.Y / 2, 0))
	part.Parent = parent
end

--[[
    The doorway and window check: a target bot just inside each marker and
    a viewer bot out along its opening's axis, both idle on laid platforms,
    in batches, each viewer's sink connected as it is built, and every
    bot's view on the relay's workers where the server started some, its
    mode line printed once the first batch has settled. A marker fails
    when the body set finds its target visible at a tick of the batch's
    hold while its viewer isn't sent it, those only the hull set would fail
    count beside, and one the body set never sees is unplaced. It passes
    when it ran cleanly and judges no gate
--]]

function Reveals.openings(limit: number?): (boolean, string)
	-- Required here, so this module's pure parts load without the dev game, as its cases load them
	local Fleet: any = require(ServerScriptService.Server.Bots.Fleet)
	local Game: any = require(ServerScriptService.Server.Game)

	local server: Tread.Server, shared: Tread.Shared, settings: Tread.ServerSettings = Game.get()
	Fleet.start()
	if #Fleet.entries() > 0 then
		return false, `another run's {#Fleet.entries()} bots are still on the server`
	end

	local testContent: Instance? = Workspace:FindFirstChild("TestContent")
	if not testContent then
		return false, "Workspace.TestContent is missing, so the dev game's casts take no platform laid"
	end

	local all: { BasePart }, missing: { string } = markers()
	if #missing > 0 then
		return false, `the marker folders {table.concat(missing, ", ")} are missing`
	end

	local count: number = #all
	if limit then
		count = math.min(limit, count)
	end

	local include: { Instance }? = shared.collision.include
	if not include then
		return false, "the dev game's collision names no parts for the openings' casts to meet"
	end

	local params: RaycastParams = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = include
	params.RespectCanCollide = true

	local function free(origin: Vector3, direction: Vector3): number
		local hit: RaycastResult? = Workspace:Raycast(origin, direction, params)
		if hit then
			return hit.Distance
		end

		return direction.Magnitude
	end

	local sizes: Sizes = {
		probe = PROBE,
		view = VIEW,
		margin = MARGIN,
		inside = INSIDE,
		radius = shared.step.radius,
		standing = shared.step.standing,
		eye = shared.step.eyeStanding,
	}

	-- Every pair placed before any platform is laid, so no platform meets another opening's casts
	local openings: { Opening } = {}
	for index: number = 1, count do
		local marker: BasePart = all[index]
		table.insert(openings, {
			marker = marker,
			placement = Reveals.place(marker.CFrame, free, sizes),
			target = nil,
			viewer = nil,
			key = nil,
			held = {},
			stop = nil,
			seen = false,
			failed = false,
			hullFailed = false,
			failOpens = 0,
		})
	end

	-- Required past the refusals, whose cases stand in for the dev game and its fleet, which Run's own requires load
	local Run: any = require(ServerScriptService.Server.Bots.Run)
	local workers: number = Run.workers()

	-- Each view is homed when it is made, so the mode is set before any bot joins, and put back off once they are gone
	if workers > 0 then
		Relay.useWorkers(ON_WORKERS)
	end

	local blocked: Blocked = Engine.occlusion(settings.antiEsp.include)
	local folder: Folder = Instance.new("Folder")
	folder.Name = FOLDER
	folder.Parent = testContent

	local holding: boolean = false
	local problems: { string } = {}
	local bodySeen: Sighting = Reveals.sighting(BODY_SET)
	local hullSeen: Sighting = Reveals.sighting(HULL_SET)

	-- One relay tick of an opening's viewer: its hold set, and while the batch holds, its target tested on both sets
	local function sink(opening: Opening, data: buffer)
		Reveals.apply(opening.held, Tread.decode(VERSION, "tap", data))

		local target: Tread.Character? = opening.target
		local viewer: Tread.Character? = opening.viewer
		local key: Key? = opening.key
		if not holding or not target or not viewer or key == nil then
			return
		end

		local slot: number, generation: number = lifeOf(target)
		local unsent: boolean = opening.held[slot] ~= generation
		Reveals.sight(bodySeen, hullSeen, viewer:getState().eye, target:getState(), blocked)

		if bodySeen.visible then
			opening.seen = true
			opening.failed = opening.failed or unsent
		end

		opening.hullFailed = opening.hullFailed or (hullSeen.visible and unsent)

		if AntiEsp.reason(key, slot) == "FailOpen" then
			opening.failOpens += 1
		end
	end

	local function build(opening: Opening, index: number)
		local placement: Placement = opening.placement
		platform(placement.target, folder)
		platform(placement.viewer, folder)

		local lift: Vector3 = Vector3.new(0, LIFT, 0)
		local target: any = Fleet.add({
			name = `Opening{index}Target`,
			group = OPENINGS_GROUP,
			at = CFrame.new(placement.target + lift),
			steer = Programs.idle(),
			faults = nil,
			seed = SEED,
		})

		local viewer: any = Fleet.add({
			name = `Opening{index}Viewer`,
			group = OPENINGS_GROUP,
			at = CFrame.new(placement.viewer + lift),
			steer = Programs.idle(),
			faults = nil,
			seed = SEED,
		})

		opening.target = target.character
		opening.viewer = viewer.character
		opening.key = viewer.volt

		-- Straight after the viewer is built, so its sink hears its first reveal; disconnected after the batch
		Reveals.seed(opening.held, Tread.decode(VERSION, "keyframe", server:keyframe(viewer.volt)))
		opening.stop = server:observe(viewer.volt, function (_: number, data: buffer)
			sink(opening, data)
		end)
	end

	local ran: boolean, failure: any = pcall(function ()
		for first: number = 1, #openings, BATCH do
			local last: number = math.min(first + BATCH - 1, #openings)
			for index: number = first, last do
				build(openings[index], index)
			end

			task.wait(SETTLE)

			-- Once the first batch's views are made, so the line counts where they went
			if first == 1 then
				print(Run.mode(LABEL, ON_WORKERS))
			end

			holding = true
			task.wait(HOLD)
			holding = false

			for index: number = first, last do
				local stop: (() -> ())? = openings[index].stop
				if stop then
					stop()
				end
			end

			for _, problem: string in Fleet.clear() do
				table.insert(problems, problem)
			end

			folder:ClearAllChildren()
		end
	end)

	-- Everything it made goes, whatever the batches did
	holding = false
	for _, opening: Opening in openings do
		local stop: (() -> ())? = opening.stop
		if stop then
			stop()
		end
	end

	for _, problem: string in Fleet.clear() do
		table.insert(problems, problem)
	end

	folder:Destroy()

	-- So a real player who joins after the check keeps their view in process
	if workers > 0 then
		Relay.useWorkers(false)
	end

	if not ran then
		table.insert(problems, `it threw: {failure}`)
	end

	local failed: { string } = {}
	local unplaced: { string } = {}
	local hullOnly: number = 0 -- Markers only the hull set would have failed
	local failOpens: number = 0
	for _, opening: Opening in openings do
		failOpens += opening.failOpens

		if opening.failed then
			table.insert(failed, opening.marker:GetFullName())
		elseif not opening.seen then
			table.insert(unplaced, opening.marker:GetFullName())
		end

		if opening.hullFailed and not opening.failed then
			hullOnly += 1
		end
	end

	local parts: { string } = {
		`{#openings} of {#all} markers`,
		`{#failed} failed {table.concat(failed, ", ")}`,
		`{hullOnly} only the hull set would have failed`,
		`{#unplaced} unplaced {table.concat(unplaced, ", ")}`,
		`{failOpens} fail-open ticks`,
	}

	for _, problem: string in problems do
		table.insert(parts, problem)
	end

	local line: string = `{LABEL}: {table.concat(parts, SEPARATOR)}`
	print(line)

	return #problems == 0, line
end

return Reveals
