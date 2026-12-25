--[[
    The rig pool's types: what it reads of the client settings, a rig's
    entry, a gate's requests, and its instance type, its fields and the
    methods each of its files defines, one part per file
--]]

--!strict
local Animate = require(script.Parent.Parent.Parent.Rigs.Animate)
local Config = require(script.Parent.Parent.Parent.Parent.Config)
local FirstPerson = require(script.Parent.Parent.Parent.Rigs.FirstPerson)
local Ragdoll = require(script.Parent.Parent.Parent.Rigs.Ragdoll)
local State = require(script.Parent.Parent.Parent.Parent.Step.State)
local TurnSteps = require(script.Parent.Parent.Parent.Parent.Config.TurnSteps)

type Animated = Animate.Animated
type ClientSettings = Config.ClientSettings
type Collision = State.Collision
type PerFrame = Config.PerFrame
type Place = Animate.Place
type State = State.State
type World = State.World

-- The client settings' keys the pool reads, each typed where the client settings declare it
export type Joints = index<ClientSettings, "joints">
export type Animations = index<ClientSettings, "animations">
export type Lod = index<ClientSettings, "lod">
export type Bodies = index<ClientSettings, "bodies">
export type Spectate = index<ClientSettings, "spectate">

-- A slot's look and its held item, the game's declared fields by name
export type Outfit = State.Values
export type Held = State.Values

-- The client settings the pool reads, under their own keys
export type Settings = {
	rig: index<ClientSettings, "rig">,
	joints: Joints,
	animations: Animations,
	read turnSteps: index<ClientSettings, "turnSteps">,
	dress: index<ClientSettings, "dress">,
	undress: index<ClientSettings, "undress">,
	hold: index<ClientSettings, "hold">,
	lod: Lod,
	bodies: Bodies,
	read swimPitch: index<ClientSettings, "swimPitch">,
	firstPerson: index<ClientSettings, "firstPerson">, -- Read at each pose, so a change takes at the copy's next move
	read spectate: Spectate?, -- Read the first time a rig is outlined, which errors without it
	read perFrame: PerFrame?, -- Read once, by new
	read pool: index<ClientSettings, "pool">,
	read rigFolder: index<ClientSettings, "rigFolder">, -- Read once, by new
	read smoothing: { read turn: number?, read idleFeet: number? }?, -- Facing ease and idle leg blend
}

export type Marker = (slot: number, marker: string, value: string) -> ()

-- One cosmetic recoil kick on a drawn rig's aim, in radians, eased out over its seconds from its os.clock start
export type Kick = { pitch: number, yaw: number, started: number, duration: number }

export type Entry = {
	rig: Model,
	root: BasePart,
	joints: { [string]: AnimationConstraint }, -- Its own joint instances, by logical name
	slot: number?, -- The slot it is checked out for, nil while pooled
	holding: boolean, -- Whether hold has put an item on it
	drawn: boolean, -- Whether it is in Workspace, inside the draw distance
	outlined: boolean, -- Whether it is drawn under the spectate outline
	placed: vector?, -- Where its last pose put its feet, nil before the first
	facing: number,
	swimPitch: number?, -- Forward radians at the last pose, nil while the root is upright
	offsetYaw: number?, -- Where the camera's back points when the copy stands behind it
	offsetBack: number?, -- The distance of that offset, nil on world rigs
	stepping: State?, -- An idle pose awaiting this frame's turn observation and switch grant
	target: CFrame, -- Where its root stands once the frame's move is made, which its feet plant from
	raised: CFrame?, -- Its target the nudge higher, made at its first raise, nil from each change of target until then
	lifts: boolean, -- Whether the frame's move puts its root at raised, on alternate frames its target holds
	sleeping: boolean?, -- A sleeper loops the downed track even while falling
	lying: boolean, -- Whether its last pose was in the Downed posture, which leaves its root unmoved once on its target
	queued: boolean, -- Whether the frame's move holds its root
	distance: number, -- Studs from the viewer at its last draw, the farthest before one
	state: State?, -- What its last draw was handed, for a draw or a switch the frame's end grants
	pitch: number,
	back: number,
	heading: number, -- The facing its last draw was handed, the owner's eased one
	full: boolean,
	admitted: boolean, -- Whether the frame's end let its next draw put it into the Workspace
	dying: boolean, -- Whether it holds its pose while its ragdoll waits for the frame's end
	frozen: boolean, -- Whether it stands in Workspace holding its pose, a hidden player's body, until its next pose
	push: vector?, -- The attack's direction its ragdoll starts with, nil for no push
	animated: Animated?, -- Its tracks, from its first draw until it ragdolls
	body: Ragdoll.Body?, -- Its ragdoll, once it dies
	kicks: { Kick }, -- The recoil kicks on its aim, still easing or not yet dropped
	headYaw: number, -- Its head offset, radians, as turn last gave it
	headPitch: number,
}

-- One kind of costly work's requests, each a rig's, which the frame's end grants up to the kind's cap
export type Gate = {
	cap: number?, -- The most granted a frame, nil to start each request at once
	held: boolean, -- Whether a request stands until granted, as a ragdoll's, or must be asked again each frame
	waiting: { Entry }, -- Requests past the cap in frames before, in the order they came
	waits: { [Entry]: boolean }, -- The same by rig
	asked: { Entry }, -- Requests made since the frame before ended, in the order made
	distances: { [Entry]: number }, -- Each standing request's studs from the viewer, nil once granted or dropped
	ranks: { [Entry]: number }, -- Each of those since the frame before by its place in asked, which settles a tie
	fresh: { Entry }, -- The frame's end's new requests, nearest first
	order: { Entry }, -- The order the frame's end grants in
	nearer: (a: Entry, b: Entry) -> boolean,
}

export type Fields = {
	_settings: Settings,
	_steps: TurnSteps.Pair?, -- The two IDs and angle read once at startup, nil until another boot if absent
	_template: Model, -- The pool's own readied clone of the game's template, which every rig is cloned from
	_drawDistance: number,
	_collision: Collision,
	_world: World?, -- The world whose casts each plant reads as they stand then, nil to plant through _collision
	_bend: number, -- The most radians of aim pitch either way a Waist takes, math.huge for no limit
	_rootHeight: number, -- The template's root above its lowest point, so a rig's feet stand on a state's position
	_headHeight: number, -- Studs from the root to the template's head along its up axis
	_places: { Place },
	_folder: Instance, -- Where rigs are drawn, the settings' rigFolder or the pool's own
	_made: boolean, -- Whether the pool made _folder, so destroy destroys it
	_pool: { Entry }, -- Rigs ready for a slot, out of Workspace
	_slots: { [number]: Entry },
	_rigs: { Entry }, -- Every rig built and not yet destroyed, pooled or not
	_markers: { [string]: { string } }, -- Each animation's marker names by its AnimationId, once read
	_reading: { [string]: boolean }, -- The AnimationIds whose markers are being or have been read
	_listeners: { [{ nil }]: Marker },
	_layering: RBXScriptConnection?, -- The PreSimulation layer, from the first draw until destroy
	_queued: { Entry }, -- The rigs whose roots the frame's move takes, in the order first posed
	_frozen: { Entry }, -- The frozen rigs, which no pose reaches, so the frame's end queues the roots a pose would have
	_moved: { BasePart }, -- BulkMoveTo's lists, reused for every frame's move
	_targets: { CFrame },
	_switches: Gate, -- Track switches from one track to another
	_draws: Gate, -- Draws that put a rig into the Workspace
	_ragdolls: Gate, -- Ragdolls started
	_recycleHidden: boolean, -- Whether a hidden player goes back to the pool instead of holding a pose
	_spare: number?, -- The rigs the pool keeps built outside the Workspace, nil for none
	_builds: number?, -- The most of those built a frame, nil for every one missing at once
	_own: number?, -- The slot checked out as the local player's own, nil while none is
	_copy: Entry?, -- Its first-person copy, held apart from every slot, nil while it has none
	_watched: number?, -- The spectated target's slot, whose world rig takes the local player's rig setting
	_speed: number, -- Every rig's track speed, a share of each track's authored speed
	_eased: number?, -- The owner's drawn facing, radians, nil before its first pose as the owner's
	_easedAt: number, -- The os.clock of the pose that last set it
	_firstPerson: FirstPerson.FirstPerson, -- What the local player sees of their own rigs
	_container: Model?, -- What the outlined rigs are drawn in, made the first time one is
	_destroyed: boolean,
}

export type Own = {
	_build: (self: Rigs) -> Entry,
	setDrawDistance: (self: Rigs, distance: number) -> (),
	destroy: (self: Rigs) -> (),
}

export type Pool = {
	checkout: (self: Rigs, slot: number, outfit: Outfit, own: boolean?) -> Model,
	_take: (self: Rigs, outfit: Outfit) -> Entry?,
	_giveBack: (self: Rigs, entry: Entry) -> (),
	_entry: (self: Rigs, slot: number, member: string) -> Entry,
	dress: (self: Rigs, slot: number, outfit: Outfit) -> (),
	hold: (self: Rigs, slot: number, held: Held?) -> (),
	release: (self: Rigs, slot: number) -> (),
	_disown: (self: Rigs) -> (),
	_put: (self: Rigs, entry: Entry) -> (),
	_forgo: (self: Rigs, entry: Entry) -> (),
	_stock: (self: Rigs) -> (),
}

export type Draw = {
	pose: (self: Rigs, slot: number, state: State, distance: number, pitch: number, sleeping: boolean?) -> (),
	_draw: (
		self: Rigs,
		entry: Entry,
		state: State,
		distance: number,
		pitch: number,
		back: number,
		facing: number
	) -> (),
	frame: (self: Rigs) -> (),
	_switch: (self: Rigs, entry: Entry) -> (),
	_first: (self: Rigs, entry: Entry) -> (),
	_move: (self: Rigs) -> (),
	kick: (self: Rigs, slot: number, pitch: number, yaw: number, duration: number) -> (),
}

export type Tracks = {
	turn: (self: Rigs, slot: number, headYaw: number, headPitch: number) -> (),
	_animate: (self: Rigs, entry: Entry) -> Animated,
	_read: (self: Rigs, id: string, animation: Animation) -> (),
	_layer: (self: Rigs, dt: number?) -> (),
	_publish: (self: Rigs, entry: Entry, marker: string, value: string) -> (),
	setSpeed: (self: Rigs, speed: number) -> (),
	onMarker: (self: Rigs, callback: Marker) -> () -> (),
}

export type Deaths = {
	ragdoll: (self: Rigs, slot: number, body: number, push: vector?) -> (),
	_start: (self: Rigs, entry: Entry) -> (),
	lie: (self: Rigs, slot: number, body: number) -> (),
	_rekey: (self: Rigs, entry: Entry, slot: number, body: number) -> (),
	freeze: (self: Rigs, slot: number) -> boolean,
	_thaw: (self: Rigs, entry: Entry) -> (),
}

export type View = {
	placeOf: (self: Rigs, slot: number) -> vector?,
	watch: (self: Rigs, slot: number?) -> (),
	outline: (self: Rigs, slot: number, outlined: boolean) -> (),
	_holder: (self: Rigs, entry: Entry) -> Instance,
	show: (self: Rigs, part: FirstPerson.Part, shown: boolean) -> (),
}

export type Rigs = Fields & Own & Pool & Draw & Tracks & Deaths & View

return {}
