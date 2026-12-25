--[[
    The client handle's types: a spectated target, the signals a game
    connects, and the handle's fields and each file's methods, one part each
--]]

--!strict
local Block = require(script.Parent.Parent.Parent.Parent.Codec.Block)
local Feed = require(script.Parent.Parent.Parent.Parent.Codec.Feed)
local Fields = require(script.Parent.Parent.Parent.Parent.Codec.Fields)
local FirstPerson = require(script.Parent.Parent.Parent.Rigs.FirstPerson)
local PlaybackTypes = require(script.Parent.Playback)
local Public = require(script.Parent.Parent.Parent.Parent.Step.Public)
local Reliable = require(script.Parent.Parent.Parent.Parent.Codec.Reliable)
local RigsTypes = require(script.Parent.Rigs)
local State = require(script.Parent.Parent.Parent.Parent.Step.State)
local Traffic = require(script.Parent.Parent.Parent.Traffic)
local Types = require(script.Parent.Parent.Parent.Parent.Types)

type Collision = State.Collision
type Footstep = Types.Footstep
type Kind = Block.Kind
type Part = FirstPerson.Part
type Platform = State.Platform
type Playback = PlaybackTypes.Playback
type PublicState = Public.State
type Slot = Types.Slot
type StepState = State.State
type Values = State.Values
type World = State.World

export type Spawned = (slot: Slot, rig: Model) -> ()
export type Despawned = (slot: Slot) -> ()
export type Marker = (slot: Slot, marker: string, value: string) -> ()
export type Heard = (step: Footstep) -> ()
export type Corrected = (size: number, flagged: boolean) -> ()
export type Teleported = (facing: number) -> ()

-- The lean and head cone a feed's OwnerState and looks step to
export type Limits = { lean: number, headCone: number }

-- A spectate's target as the moderator draws it, from the last two OwnerStates its feed brought
export type Watch = {
	slot: number,
	generation: number,
	states: number, -- The feed states held, up to two
	older: StepState,
	newer: StepState,
	spare: StepState, -- What the next feed is read into
	drawn: StepState, -- Between the two, as the last frame or eye drew it
	tick: number, -- The u16 tick with its fraction it was drawn at
	arrived: number, -- The handle's clock when the newer came
	yaw: number, -- The newest stepped command's base look, radians, and head offset, degrees
	pitch: number,
	headYaw: number,
	headPitch: number,
	rig: Model?, -- The rig the pool was last told is the target's
	died: boolean, -- Whether its death came, after which its rig is the body's and none is drawn for it
}

export type Fields = {
	_player: Player,
	_hash: number, -- The shared table's hash, which the server's handshake must match
	_verified: boolean, -- Whether the server's hash matched, before which no OwnerState or relay block is read
	_refused: boolean, -- Whether it didn't, after which the client reads and sends nothing more
	_world: World,
	_collision: Collision, -- The step's casts with no platform in them, which a playback's own world wraps
	_rigs: RigsTypes.Rigs,
	_renderDistance: number, -- Studs this client draws characters to, and asks the server to send them to
	_sendView: (distance: number) -> (), -- Hands View its distance, to go at the next flush
	_stats: Traffic.Source, -- The same Volt client that sends the owner's Moves
	_layout: Fields.Layout, -- The game's declarations, compiled
	_rates: PlaybackTypes.Rates, -- The shared table's rates
	_simulation: number, -- The shared table's simulation rate, which an OwnerState's ticks count in
	_limits: Limits,
	_radius: number, -- The client settings' bodies.radius and bodies.late, past which a death draws its body lying
	_late: number,
	_own: number?, -- The local player's slot, nil while it has none
	_generation: number, -- That slot's generation
	_outfit: Values?, -- Its look and held item, as the relay last gave them, for its rig
	_held: Values?,
	_rigged: { [number]: Slot }, -- Every slot with a rig out, bodies included
	_models: { [number]: Model },
	_deaths: { [number]: number }, -- Each body a death drew and the body's generation, which the slot table ends
	_kept: { [number]: Model }, -- Each rig the pool holds frozen, a player's anti-ESP hid, until its spawn is told again
	_stands: { [number]: vector }, -- Where each of those stands, which ends its frozen body past the render distance
	_thawed: { number }, -- The kept rigs' slots posed this frame, each spawn told once the frame's end has moved its rig
	_posed: { number }, -- The slots posed each frame: every rigged one but a ragdoll
	_outlined: { [number]: true }, -- The slots whose rigs are drawn under the spectate outline
	_states: { [number]: StepState }, -- Each remote slot's drawn state, refilled each frame
	_bodies: { StepState }, -- The live players and NPCs drawn this frame, which the owner's prediction blocks against
	_eye: vector, -- The eye and look as last drawn, the owner's or a spectated target's, which stay while it has none
	_look: vector,
	_clock: number, -- Seconds the frames have advanced
	_ticks: number?, -- The server's simulation tick unwrapped with its fraction, nil until the handshake names it
	_calls: { [number]: { number } }, -- Each platform's calls heard, by id, the latest two oldest first
	_platforms: { [number]: Platform }, -- Each platform registered on the client, by id, which a playback registers again
	_playback: Playback?, -- The clip playing, nil while none is, during which no live rig is drawn
	_watching: Watch?, -- The spectated target, nil while the client spectates none
	_feedRead: Feed.Feed, -- What each feed is read into
	_public: PublicState,
	_spawned: { [{ nil }]: Spawned },
	_despawned: { [{ nil }]: Despawned },
	_heard: { [{ nil }]: Heard },
	_teleported: { [{ nil }]: Teleported },
}

-- The methods Client/init.luau defines
export type Own = {
	networkStats: (self: Client) -> Types.NetworkReader,
	getState: (self: Client) -> PublicState?,
	getMantle: (self: Client) -> Vector3?,
}

-- The methods Client/Messages.luau defines
export type Messages = {
	_handshake: (self: Client, hash: number, tick: number) -> (),
	_announce: (self: Client) -> (),
	_teleport: (self: Client, facing: number) -> (),
	_slots: (self: Client, entries: { Reliable.Entry }) -> (),
	_leave: (self: Client) -> (),
}

-- The methods Client/Course.luau defines
export type Course = {
	_call: (self: Client, id: number, tick: number) -> (),
	_gravity: (self: Client, gravity: number, tick: number) -> (),
	addLadder: (self: Client, cframe: CFrame, size: Vector3) -> () -> (),
	addPlatform: (self: Client, platform: Platform) -> () -> (),
}

-- The methods Client/Deaths.luau defines
export type Deaths = {
	_death: (self: Client, character: number, body: number, pushX: number, pushY: number, pushZ: number) -> (),
	_bury: (self: Client, dying: Slot, slot: number, body: number, generation: number, push: vector, age: number) -> (),
}

-- The methods Client/Spectate.luau defines
export type Spectate = {
	_spectate: (self: Client, target: number?, tick: number) -> (),
	_feed: (self: Client, data: buffer) -> (),
	_view: (self: Client) -> StepState?,
	_watch: (self: Client, watching: Watch) -> (),
}

-- The methods Client/Spawns.luau defines
export type Spawns = {
	_reveal: (self: Client, slot: number, kind: Kind, player: Player?, outfit: Values, held: Values?) -> (),
	_spawn: (self: Client, slot: number, kind: Kind, player: Player?, outfit: Values, held: Values?) -> (),
	_take: (self: Client, slot: number, outfit: Values, held: Values?) -> Model?,
	_forget: (self: Client, slot: number) -> (),
	_despawn: (self: Client, slot: number) -> (),
	_hide: (self: Client, slot: number, frozen: boolean) -> (),
	_dress: (self: Client, slot: number, outfit: Values) -> (),
	_hold: (self: Client, slot: number, held: Values?) -> (),
}

-- The methods Client/Render.luau defines
export type Render = {
	_outline: (self: Client, slot: number, outlined: boolean) -> (),
	_place: (self: Client, dt: number, viewed: StepState?) -> (),
	_frame: (self: Client, dt: number) -> (),
}

-- The methods Client/Display.luau defines
export type Display = {
	getEye: (self: Client) -> (Vector3, Vector3),
	kick: (self: Client, slot: Slot, pitch: number, yaw: number, duration: number) -> (),
	getRenderTime: (self: Client) -> number,
	setRenderDistance: (self: Client, studs: number) -> (),
	showBody: (self: Client, part: Part, shown: boolean) -> (),
}

-- The methods Client/Clips.luau defines
export type Clips = {
	play: (self: Client, ticks: { buffer }, withheld: { buffer }?) -> Playback,
	_resume: (self: Client) -> (),
}

-- The methods Client/Signals.luau defines
export type Signals = {
	_footstep: (self: Client, step: Block.Footstep) -> (),
	_hear: (self: Client, step: Block.Footstep) -> (),
	onCorrected: (self: Client, callback: Corrected) -> () -> (),
	onTeleported: (self: Client, callback: Teleported) -> () -> (),
	onMarker: (self: Client, callback: Marker) -> () -> (),
	onFootstep: (self: Client, callback: Heard) -> () -> (),
	onSpawned: (self: Client, callback: Spawned) -> () -> (),
	onDespawned: (self: Client, callback: Despawned) -> () -> (),
}

export type Client = Fields & Own & Messages & Course & Deaths & Spectate & Spawns & Render & Display & Clips & Signals

return {}
