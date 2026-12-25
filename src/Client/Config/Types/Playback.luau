--[[
    The clip playback's types: what the client handle hands it, what a clip
    is read into, and its instance type, its fields and the methods each of
    its files defines, one part per file
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Parent.Codec.Block)
local Feed = require(script.Parent.Parent.Parent.Parent.Codec.Feed)
local Fields = require(script.Parent.Parent.Parent.Parent.Codec.Fields)
local Keyframe = require(script.Parent.Parent.Parent.Parent.Codec.Keyframe)
local RigsTypes = require(script.Parent.Rigs)
local State = require(script.Parent.Parent.Parent.Parent.Step.State)
local Tap = require(script.Parent.Parent.Parent.Parent.Codec.Tap)
local Types = require(script.Parent.Parent.Parent.Parent.Types)

type Collision = State.Collision
type Footstep = Block.Footstep
type Kind = Block.Kind
type Layout = Fields.Layout
type Look = Feed.Look
type Platform = State.Platform
type Slot = Types.Slot
type StepState = State.State
type Values = State.Values
type World = State.World

-- The lean and head cone a record's last byte and a frame's looks step to
export type Limits = { lean: number, headCone: number }

-- The shared table's rates, in Hz
export type Rates = { simulation: number, relay: number }

-- What the client handle hands a playback, and the signals it raises for it
export type Settings = {
	rigs: RigsTypes.Rigs, -- The client's own pool, which no live rig holds while a playback runs
	world: World, -- The client's world, whose settings, water, rules and hit shapes the clip's own world shares
	collision: Collision, -- The step's casts with no platform in them, which the clip's world wraps with its own
	platforms: { Platform }, -- Every platform registered on the client, which the clip's world registers again
	clock: number?, -- The server's simulation tick as the client counts it, nil before the handshake names it
	layout: Layout, -- The game's declarations, compiled
	limits: Limits,
	rates: Rates,
	eye: vector, -- Where the eye was last drawn, which it stays at until the clip draws one
	look: vector,
	spawned: (slot: Slot, rig: Model) -> (),
	despawned: (slot: Slot) -> (),
	heard: (step: Footstep) -> (),
	ended: () -> (), -- The handle's own end of the playback, which draws the live characters again
}

-- One tap frame as read, at its relay tick unwrapped from the keyframe's
export type Parsed = {
	tick: number,
	frame: Tap.Frame,
	index: number, -- Its place in the list it came in, which a refusal names
}

-- One OwnerState of the target's, as the frame at its relay tick carried it
export type Owner = {
	tick: number, -- The frame's relay tick, unwrapped from the keyframe's
	simulation: number, -- The simulation tick its command ran on, counted on from the first OwnerState's
	lag: number, -- Relay ticks the target's view of the others ran behind it
	id: number, -- The target's character, its slot plus its generation times 4,096
	state: StepState,
}

-- What a slot shows from a clip tick on: its stretch open or not, with its life, kind and whether it is withheld
export type Mark = {
	at: number,
	after: boolean, -- True when it holds only past at, false from at on
	open: boolean,
	generation: number,
	kind: Kind,
	withheld: boolean,
	first: number, -- Its stretch's first sample
	falls: number, -- The first fall of the place its sleeper lies in
}

-- A moved sleeper's fall, from the clip tick its record arrived
export type Fall = {
	at: number,
	from: vector,
	fromYaw: number,
	to: vector,
	toYaw: number,
}

-- A look or held part of one life, from the clip tick its block arrived; a held part's values are nil for none
export type Part = {
	at: number,
	generation: number,
	values: Values?,
}

-- One slot as the clip has it, built once: what it shows over the clip, its samples, falls and parts
export type Track = {
	slot: number,
	marks: { Mark },
	ticks: { number }, -- Each sample's relay tick, oldest first within a stretch
	arrivals: { number }, -- The clip tick each sample's block arrived, its own tick but for a reveal's past, rising
	records: { buffer }, -- Each sample's record, until they are packed below
	sampleTicks: buffer, -- The ticks and records packed as the interpolation's sample reads them
	sampleRecords: buffer,
	falls: { Fall },
	looks: { Part },
	lookTicks: { number },
	helds: { Part },
	heldTicks: { number },

	-- The live rules' state for the slot as the clip's blocks are read, in the order they arrived
	life: number?, -- Its generation
	kind: Kind?, -- The open stretch's kind, nil while none is open
	changed: number?, -- The tick of the newest reveal or hide this life applied
	hide: number?, -- A waiting hide's tick
	closing: number, -- The clip tick that hide closes the stretch at, once the render time reaches it
	withheldAt: number?, -- The newest withheld record's tick, while the stretch is withheld
	first: number,
	fallFirst: number,
	place: vector?, -- Where a sleeper's newest record lies, nil before one in this place
	placeYaw: number,
	gravity: number, -- The keyframe's, which its sleepers' falls are drawn under
}

-- A slot with a clip rig out of the pool, and what the rig was last given
export type Drawn = {
	slot: Slot,
	generation: number,
	look: Part?,
	held: Part?,
	shown: boolean, -- Whether its last pose drew it
	outlined: boolean,
	state: StepState, -- What each render draws it from
	seen: number, -- The render that last kept it out
}

export type Fields = {
	_settings: Settings,
	_rigs: RigsTypes.Rigs,
	_world: World, -- The clip's own world: the platforms called at the keyframe's presses, which the eye meets
	_limits: Limits,
	_rate: number, -- rates.relay
	_share: number, -- Simulation ticks a relay tick
	_start: number, -- The keyframe's relay tick, which every clip tick counts on from
	_gravity: number, -- The keyframe's, studs/s², which the clip's sleepers fall under
	_length: number, -- Seconds from the keyframe to the last frame
	_offset: number, -- The server's simulation tick less the clip's own count of it
	_owners: { Owner },
	_ownerTicks: { number },
	_frameTicks: { number }, -- Each observed frame's relay tick
	_owned: { boolean }, -- Whether each carries an OwnerState
	_commands: { Look }, -- The looks of the target's stepped commands, oldest first
	_commandTicks: { number },
	_steps: { Footstep }, -- The footsteps, oldest first
	_stepTicks: { number },
	_tracks: { Track },
	_tracked: { [number]: Track }, -- By slot
	_drawn: { [number]: Drawn }, -- Each slot with a clip rig out, by slot
	_watched: number?, -- The slot the pool was last told is the target's
	_target: StepState, -- The target as the last render drew it
	_eye: vector,
	_look: vector,
	_time: number?, -- The last render's time, nil before the first
	_framed: number?, -- The time the last frame saw
	_seeked: boolean, -- Whether a render since the last frame was a seek
	_speed: number, -- The track speed the pool was last given
	_renders: number,
	_ended: boolean,
}

export type Own = {
	destroy: (self: Playback) -> (),
}

export type Blocks = {
	_track: (self: Playback, slot: number) -> Track,
	_enter: (self: Playback, slot: number, generation: number, tick: number) -> Track?,
	_key: (self: Playback, keyframe: Keyframe.Keyframe) -> (),
	_wear: (self: Playback, track: Track, generation: number, tick: number, look: buffer, held: buffer) -> (),
	_looks: (self: Playback, tick: number) -> (),
	_relay: (self: Playback, data: buffer, tick: number, frame: number) -> (),
	_withheld: (self: Playback, data: buffer, tick: number, index: number) -> (),
	_hide: (self: Playback, track: Track, tick: number) -> (),
	_pack: (self: Playback, track: Track) -> (),
}

export type View = {
	_timing: (self: Playback, clip: number) -> (number, number),
	_at: (self: Playback, clip: number) -> number,
	_reach: (self: Playback, tick: number) -> number,
	between: (older: StepState, newer: StepState, t: number, into: StepState) -> number,
	_view: (self: Playback, clip: number, drawn: number) -> number?,
	eye: (self: Playback) -> (vector, vector),
}

export type Render = {
	ride: (state: StepState) -> boolean,
	pitchOf: (look: vector) -> number,
	render: (self: Playback, time: number) -> (),
	_hear: (self: Playback, from: number, to: number) -> (),
	frame: (self: Playback, dt: number) -> (),
}

export type Checkout = {
	_out: (self: Playback, slot: number, generation: number, kind: Kind, withheld: boolean, clip: number) -> Drawn?,
	_outline: (self: Playback, slot: number, drawn: Drawn, outlined: boolean) -> (),
	_release: (self: Playback, slot: number, drawn: Drawn) -> (),
	slotOf: (self: Playback, slot: number) -> Slot?,
}

export type Playback = Fields & Own & Blocks & View & Render & Checkout

return {}
