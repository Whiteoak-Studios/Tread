--[[
    Checks the three tables a game starts Tread with, erroring on the first
    key missing or wrong by its full path, and hashes the shared table the
    server's handshake sends, so a client built with another never connects
--]]

--!strict
local Checks = require(script.Checks)
local Constants = require(script.Parent.Constants)
local Encode = require(script.Encode)
local Hash = require(script.Parent.Codec.Hash)
local Specs = require(script.Specs)
local State = require(script.Parent.Step.State)
local Turns = require(script.TurnSteps)
local Types = require(script.Parent.Types)
local Walk = require(script.Walk)

local VERSION: string = string.pack("<I2", Constants.CODEC_VERSION) -- The handshake covers the meaning of each byte
local SHARED_PATH: string = Specs.SHARED_PATH
local SERVER_PATH: string = Specs.SERVER_PATH
local CLIENT_PATH: string = Specs.CLIENT_PATH

type Character = Types.Character
type Command = State.Command
type Fields = State.Fields
type GameCollision = State.GameCollision
type Rules = State.Rules
type Settings = State.Settings
type Values = State.Values
type Water = State.Water

-- A slot's look and its held item, the game's slot-table and held-item fields by name
type Outfit = Values
type Held = Values

export type Shape = Types.Shape

-- A posture's hit shapes: the body capsule, the zones by name, and the height the upper body tilts about
type PostureShapes = {
	body: Shape,
	zones: { [string]: Shape },
	waist: number,
}

-- One inbound endpoint's rate: what a player may send a second, and the most they may save up
type Rate = {
	perSecond: number,
	burst: number,
}

-- A point an enemy pair's ray aims at, in studs from the target's feet
export type AimPoint = {
	read up: number, -- Straight up
	read side: number, -- Across the line from the viewer's eye to the target, positive to the viewer's right
	read lead: boolean?, -- Cast from the eye moved over the look-ahead to the point moved by the target's velocity
}

-- A posture's aim points in the order their rays are cast
export type AimPoints = { read [number]: AimPoint }

-- Every posture's, 1 to PLAYER_RAYS each
export type Aim = { read Stand: AimPoints, read Crouch: AimPoints, read Downed: AimPoints }

-- A distance band's send rates in Hz: the rate it aims for, and the floor a viewer past its soft budget may cut it to
export type Band = {
	aim: number,
	floor: number,
}

-- The edge between two bands, in studs: a character comes inside it nearer than enter and goes out past leave
export type Edge = {
	enter: number,
	leave: number,
}

-- The crowd cap: the players a viewer is sent at their band's rates, nearest first, and the most the rest aim for and
-- the least they are cut to, in Hz
export type Crowd = {
	size: number,
	rate: number,
	floor: number,
}

-- The far rate under load: the relay runs in a row over relay.budget that lower the farthest band, and in a row under
-- it that put it back, and what its aim and floor are multiplied by while lowered, above 0 and at most 1
export type UnderLoad = {
	runs: number,
	scale: number,
}

-- A ragdoll joint's limits in degrees, its BallSocketConstraint's UpperAngle, TwistLowerAngle and TwistUpperAngle
type JointLimit = {
	tilt: number, -- The cone the joint may tilt in
	twistLower: number, -- The twist about its axis, from lower to upper
	twistUpper: number,
}

-- A key one of these tables leaves optional is read only, as Tread only reads it, so a table a game builds in its own
-- module fits with the key given. One built there without the key fits once the game types it by its name here

-- Each posture's hit shapes, and how far from level, in degrees, the aim pitch bends the upper body at most, the shapes
-- and the drawn Waist alike; with none, they bend the whole pitch
export type HitShapes = {
	Stand: PostureShapes,
	Crouch: PostureShapes,
	Downed: PostureShapes,
	read bend: number?,
}

-- The distance bands, and each optional limit on their rates
export type Tiers = {
	bands: { Band }, -- Nearest first, 1 to MAX_BANDS of them
	edges: { Edge }, -- One fewer than the bands, the nearest first, each between the band it follows and the next

	-- The aim and floor a player outside a viewer's view cone is held to, Hz, the cone's half-angle in degrees, and the
	-- studs inside which no player is held to it; with none, no player is
	read outOfView: { rate: number, cone: number, radius: number }?,

	read crowd: Crowd?, -- With none, every player a viewer is sent goes at its band's rates
	read underLoad: UnderLoad?, -- Needs relay.budget; with none, no band's rates change under load
}

-- The relay's optional behaviors, each flag left out or false off
export type Relay = {
	read changes: boolean?, -- Each record goes as its change since what the viewer last acknowledged, not whole
	read workers: number?, -- The Actor workers that take the viewers' turns, left out or 0 none
	read timeout: number?, -- Seconds a round out on the workers may take before it is given up, which workers need
	read clocks: boolean?, -- The relay times each part of its runs for stats
	read budget: number?, -- Seconds of the server's own script a run may take before the viewers left wait for the next
	read split: boolean?, -- A calm tick sends its blocks a Heartbeat later, to spread its work over its frames
	read past: boolean?, -- A reveal of a player anti-ESP had hidden carries its last few records, which needs changes
}

-- Whether a player whose check agrees with the server's state is sent an acknowledgment in place of its OwnerState,
-- left out or false not
export type Owner = { read checks: boolean? }

-- Synchronous contact with the closed segment from origin through origin + direction, in studs
export type TerrainBlocked = (origin: Vector3, direction: Vector3) -> boolean

export type AntiEsp = {
	read aim: Aim,
	lookAheadMin: number, -- Seconds
	lookAheadMax: number,
	slice: number, -- Seconds it may take a Heartbeat
	hiddenRate: number, -- Hz
	nearRadius: number, -- Studs from the viewer's eye inside which a hidden pair is rechecked every server tick instead
	visibleRate: number, -- Hz
	hold: number, -- Seconds
	failOpen: number,
	lyingShare: number, -- Seconds of each slice, at most slice, kept for sleeper and body pairs while any wait
	include: { Instance }, -- What its rays may hit, CanCollide on or off: the occluder folder, and Terrain
	-- Whether the slice's timers, walks and queue drains stop at its deadline as its tests do, left out or false not
	read whole: boolean?,
	read terrainBlocked: TerrainBlocked?, -- Before include, left out for native occlusion alone
}

-- Studs inside which an NPC is sent every relay tick, Hz beyond, and studs past which none is, and the seconds a tick's
-- NPC steps may take before the NPCs left wait a tick, left out no limit
export type Npcs = { near: number, farRate: number, range: number, read budget: number? }

-- Seconds a bot's connection reports, and whether every bot is taken as agreeing with its OwnerState, left out or false
-- not
export type Bots = { rtt: number, read agree: boolean? }

-- How fast the visual error offset shrinks a second, the studs past which a correction snaps, and how fast, a second,
-- the local player's own drawn turn eases toward their facing, left out or 0 not at all
export type Smoothing = {
	decay: number,
	snap: number,
	read turn: number?,
	read idleFeet: number?, -- Seconds to blend uneven ground corrections, or omitted to plant every idle contact
}

-- Two leg clips and the angle in degrees at which to take a step
export type TurnSteps = Turns.Settings

-- The most of each costly kind of rig work the client starts a frame, each left out to start all of it at once: track
-- switches, rigs put into the Workspace, ragdolls, and spare rigs built toward pool.spare
export type PerFrame = {
	read switches: number?,
	read draws: number?,
	read ragdolls: number?,
	read builds: number?,
}

-- The table both entry points take, which the server's handshake hashes
export type Shared = {
	rates: { simulation: number, relay: number }, -- Hz

	ticks: {
		standIn: number, -- Ticks a stand-in repeats held inputs
		ahead: number, -- How far ahead a command may run before it is dropped
		queueWait: number, -- The cap on a shot's queue wait in the rewind
		leadMin: number, -- The queue the client's clock holds at the server
		leadMax: number,
		nudge: number, -- The largest share the client's clock is nudged by
		resync: number, -- How far the command clock may drift before it snaps
		debt: number, -- The time debt a frozen client keeps, at least 1 tick
	},

	step: Settings,
	tolerances: { Ground: number, Air: number, Swim: number, Ladder: number, Rider: number, Mantle: number }, -- Quanta
	hitShapes: HitShapes,
	collision: GameCollision,
	water: Water?,
	rules: Rules,
	fields: Fields,
}

-- The server entry point's own settings
export type ServerSettings = {
	rates: { move: Rate, view: Rate }, -- One per inbound endpoint Tread's schema declares, keyed by its name
	catchUp: number, -- The most ticks one Heartbeat may run
	slots: { reserve: number }, -- The slots sleepers may never take
	relevancy: { enter: number, leave: number }, -- Studs

	tiers: Tiers,
	read relay: Relay?,
	read owner: Owner?,
	weights: { near: number, far: number, shooter: number, cone: number }, -- The allocator's priorities
	shotNear: { rate: number, seconds: number },
	budget: { soft: number, hard: number }, -- KB/s a viewer gets across every Volt stream

	antiEsp: AntiEsp,

	footsteps: {
		-- Studs each kind of step is heard at, keyed walk, sprint, jump and land; a kind with none is silent. A map,
		-- since under the new type checker a game's own table naming every kind fits no optional key
		range: { [string]: number },
		stride: { walk: number, sprint: number }, -- Studs a culled enemy covers a step
	},

	sleepers: { radius: number, rays: number, retest: number, rate: number, hold: number },
	npcs: Npcs,
	history: { seconds: number },

	rewind: {
		ceiling: number, -- Seconds
		rttCap: number,
		delayMin: number,
		delayMax: number,
		extra: number, -- Ticks
		band: number,
		bandSigmas: number,
		bandMax: number,
		rttSmoothing: number, -- Seconds, the time constant each connection's round trip and jitter are smoothed over
	},

	teleport: { timeout: number },

	beforeCommand: (character: Character, command: Command) -> (),
	prestream: ((player: Player, at: CFrame) -> any)?, -- Returns a Promise that resolves once the destination is ready
	bots: Bots?, -- Only a server that creates bots sets it
}

-- The client entry point's own settings
export type ClientSettings = {
	sample: (command: Command) -> (), -- Fills the command Tread is about to send with this tick's input
	look: () -> (number, number, number, number), -- This frame's base yaw and pitch, radians, and head offset, degrees
	rig: Model, -- The rig template
	joints: { [string]: string }, -- Each logical joint's name in the template
	read turnSteps: TurnSteps?, -- A pair of in-place leg clips, read at startup
	animations: { [string]: Animation }, -- One for each locomotion state Tread plays, by the state's name
	dress: (rig: Model, outfit: Outfit, copy: boolean) -> (),
	undress: (rig: Model) -> (),
	hold: (rig: Model, held: Held?) -> (),
	interpolation: { delay: number, delayMax: number, scaleMin: number, scaleMax: number },

	bodies: {
		radius: number, -- Studs
		late: number, -- Seconds
		minSeconds: number,
		maxSeconds: number,
		check: number,
		settleSpeed: number, -- Studs/s
		pushSpeed: number,
		pushUpBias: number,
		jointLimits: { [string]: JointLimit }, -- By logical joint
	},

	-- The outline a spectating moderator sees every other player with through walls, transparencies from 0 to 1
	spectate: {
		outline: { fill: Color3, fillTransparency: number, outline: Color3, outlineTransparency: number },
	},

	smoothing: Smoothing,
	drawDistance: { desktop: number, console: number, phone: number, tablet: number }, -- Studs
	lod: { full: number, footIk: number, aim: number },
	read swimPitch: number?, -- Forward degrees added to moving swimmers, 0 or absent for a clip already horizontal
	firstPerson: {
		back: number, -- Studs the copy sits behind the body's facing
		read swimPitch: number?, -- Overrides swimPitch for the copy alone, 0 to keep its clip as authored
		read headShadow: boolean?, -- Cast a round shadow for the hidden head when the final camera clears it
	},
	read rigFolder: Instance?, -- The Workspace or a folder in it rigs draw in; with none, the pool's own TreadRigs
	read perFrame: PerFrame?, -- With none, every kind starts all of its work at once
	read pool: { read spare: number, read recycleHidden: boolean? }?, -- Spare rigs and immediate reuse on a hide
}

local Config = {}

--[[
    Checks the shared table and the server settings before the server does
    anything else, erroring on the first key missing or wrong, named by its
    full path with what it expected and what it got
--]]

function Config.server(shared: Shared, server: ServerSettings)
	Checks.shared(shared)
	Checks.server(server)
end

--[[
    Checks distance bands and their edges as the server's check does
    tiers.bands and tiers.edges, erroring on the first wrong, named by its
    path under server.tiers
--]]

function Config.bands(bands: { Band }, edges: { Edge })
	local path: string = `{SERVER_PATH}.tiers`
	Walk.check(Specs.BANDS, bands, `{path}.bands`)
	Walk.check(Specs.EDGES, edges, `{path}.edges`)
	Checks.bands(bands, edges, path)
end

--[[
    Checks a crowd cap as the server's check does tiers.crowd, erroring on
    the first wrong, named by its path under server.tiers.crowd
--]]

function Config.crowd(crowd: Crowd)
	local path: string = `{SERVER_PATH}.tiers.crowd`
	Walk.check(Specs.CROWD, crowd, path)
	Checks.crowd(crowd, path)
end

--[[
    Checks the far rate under load as the server's check does
    tiers.underLoad, erroring on the first wrong, named by its path under
    server.tiers.underLoad. Whether relay.budget is given is the caller's
--]]

function Config.underLoad(underLoad: UnderLoad)
	Walk.check(Specs.UNDER_LOAD, underLoad, `{SERVER_PATH}.tiers.underLoad`)
end

--[[
    Checks the shared table and the client settings before the client does
    anything else, erroring as the server's check does. The crouch slide's
    animation is required only where the shared table gives the slide.
    Return the frozen pair now, before any rig creation can run game code
--]]

function Config.client(shared: Shared, client: ClientSettings): Turns.Pair?
	Checks.shared(shared)
	-- An incomplete turn pair disables the effect without weakening any other setting or changing the game's table
	local checked: any = client
	local settings: TurnSteps? = if type(client) == "table" then client.turnSteps else nil
	local pair: Turns.Pair? = Turns.read(settings)
	if settings ~= nil and not pair then
		checked = table.clone(client)
		checked.turnSteps = nil
		warn("Tread disabled client.turnSteps until the next start. Supply two distinct animations and a valid angle.")
	end
	Walk.check(Specs.CLIENT, checked, CLIENT_PATH)
	Checks.ordered(Specs.CLIENT_PAIRS, client, CLIENT_PATH)
	Checks.joints(client)

	if shared.step.slide ~= nil and client.animations.slide == nil then
		Walk.refuse(
			`{CLIENT_PATH}.animations.slide`,
			`{Walk.EXPECTED.animation}, since {SHARED_PATH}.step.slide is given`,
			nil
		)
	end

	return pair
end

--[[
    The handshake's 32-bit FNV-1a over the codec version as a little-endian
    u16, then the shared table's values except its functions, walked in
    sorted key order so equivalent tables hash alike
--]]

function Config.hash(shared: Shared): number
	local parts: { string } = { VERSION }
	Encode.value(shared, SHARED_PATH, parts)

	return Hash.text(table.concat(parts))
end

return Config
