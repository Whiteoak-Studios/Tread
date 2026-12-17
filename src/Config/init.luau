--[[
    Checks the three tables a game starts Tread with, erroring on the first
    key missing or wrong by its full path, and hashes the shared table the
    server's handshake sends, so a client built with another never connects
--]]

--!strict
local Checks = require(script.Checks)
local Encode = require(script.Encode)
local Hash = require(script.Parent.Codec.Hash)
local Specs = require(script.Specs)
local State = require(script.Parent.Step.State)
local Types = require(script.Parent.Types)
local Walk = require(script.Walk)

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

-- A posture's hit shapes: the body capsule, the zones by name, and the height a lean tilts the upper body about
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

-- A posture's aim points in the order their rays are cast. Read only, as Tread only reads them, so a list a game builds
-- in its own module fits whichever of its points lead
export type AimPoints = { read [number]: AimPoint }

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

-- The most of each costly kind of rig work the client starts a frame, each left out to start all of it at once: track
-- switches, rigs put into the Workspace, ragdolls, and spare rigs built toward pool.spare. Read only, so a table a game
-- builds in its own module fits with any of them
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
	hitShapes: { Stand: PostureShapes, Crouch: PostureShapes, Downed: PostureShapes },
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

	tiers: {
		bands: { Band }, -- Nearest first, 1 to MAX_BANDS of them
		edges: { Edge }, -- One fewer than the bands, the nearest first, each between the band it follows and the next

		-- The aim and floor a player outside a viewer's view cone is held to, Hz, the cone's half-angle in degrees,
		-- and the studs inside which no player is held to it; with none, no player is. Tread only reads it, so a
		-- tiers table a game builds in its own module fits with it or without it
		read outOfView: { rate: number, cone: number, radius: number }?,

		-- The crowd cap; with none, every player a viewer is sent goes at its band's rates. Read only, as outOfView is
		read crowd: Crowd?,

		-- The far rate under load, which needs relay.budget; with none, no band's rates change under load. Read only,
		-- as outOfView is
		read underLoad: UnderLoad?,
	},

	-- Whether each record goes as its change since what the viewer last acknowledged, left out or false whole, how
	-- many Actor workers take the viewers' turns, left out or 0 none, the seconds a round out on them may take before
	-- it is given up, which workers need, whether the relay times each part of its runs for stats, left out or false
	-- not, the seconds of the server's own script a run may take before the viewers left wait for the next, left
	-- out no limit, whether a calm tick sends its blocks a Heartbeat later to spread its work over its frames, left
	-- out or false not, and whether a reveal of a player anti-ESP had hidden carries its last few records, which needs
	-- changes, left out or false not. Read only, as tiers.outOfView is, so a game's own relay table fits
	read relay: {
		read changes: boolean?,
		read workers: number?,
		read timeout: number?,
		read clocks: boolean?,
		read budget: number?,
		read split: boolean?,
		read past: boolean?,
	}?,

	-- Whether a player whose check agrees with the server's state is sent an acknowledgment in place of its OwnerState,
	-- left out or false not. Read only, as relay is, so a game's own owner table fits
	read owner: { read checks: boolean? }?,

	weights: { near: number, far: number, shooter: number, cone: number }, -- The allocator's priorities
	shotNear: { rate: number, seconds: number },
	budget: { soft: number, hard: number }, -- KB/s a viewer gets across every Volt stream

	antiEsp: {
		read aim: { read Stand: AimPoints, read Crouch: AimPoints, read Downed: AimPoints }, -- 1 to PLAYER_RAYS each
		lookAheadMin: number, -- Seconds
		lookAheadMax: number,
		slice: number, -- Seconds it may take a Heartbeat
		hiddenRate: number, -- Hz
		-- Studs from the viewer's eye inside which a hidden pair is rechecked once every server tick, in place of
		-- hiddenRate
		nearRadius: number,
		visibleRate: number, -- Hz
		hold: number, -- Seconds
		failOpen: number,
		lyingShare: number, -- Seconds of each slice, at most slice, kept for sleeper and body pairs while any wait
		include: { Instance }, -- What its rays may hit, CanCollide on or off: the occluder folder, and Terrain
		-- Whether the slice's timers, walks and queue drains stop at its deadline as its tests do, left out or false
		-- not. Read only, so a game's own antiEsp table fits with it or without it
		read whole: boolean?,
	},

	footsteps: {
		-- Studs each kind of step is heard at, keyed walk, sprint, jump and land; a kind with none is silent. A map,
		-- since under the new type checker a game's own table naming every kind fits no optional key
		range: { [string]: number },
		stride: { walk: number, sprint: number }, -- Studs a culled enemy covers a step
	},

	sleepers: { radius: number, rays: number, retest: number, rate: number, hold: number },
	-- Studs inside which an NPC is sent every relay tick, Hz beyond, and studs past which none is, and the seconds a
	-- tick's NPC steps may take before the NPCs left wait a tick, left out no limit. Read only, so a game's own npcs
	-- table fits with it or without it
	npcs: { near: number, farRate: number, range: number, read budget: number? },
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
	-- Seconds a bot's connection reports, which only a server that creates bots sets, and whether every bot is taken
	-- as agreeing with its OwnerState, left out or false not
	bots: { rtt: number, read agree: boolean? }?,
}

-- The client entry point's own settings
export type ClientSettings = {
	sample: (command: Command) -> (), -- Fills the command Tread is about to send with this tick's input
	look: () -> (number, number, number, number), -- This frame's base yaw and pitch, radians, and head offset, degrees
	rig: Model, -- The rig template
	joints: { [string]: string }, -- Each logical joint's name in the template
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

	smoothing: { decay: number, snap: number },
	drawDistance: { desktop: number, console: number, phone: number, tablet: number }, -- Studs
	lod: { full: number, footIk: number, aim: number },
	firstPerson: { back: number }, -- Studs the first-person copy is drawn behind the world rig, along its facing
	read perFrame: PerFrame?, -- With none, every kind starts all of its work at once
	read pool: { read spare: number }?, -- The rigs the pool keeps built outside the Workspace; with none, it keeps none
}

local Config = {}

--[[
    Checks the shared table and the server settings before the server does
    anything else, erroring on the first key missing or wrong, named by its
    full path with what it expected and what it got
--]]

function Config.server(shared: Shared, server: ServerSettings)
	Checks.shared(shared)
	Walk.check(Specs.SERVER, server, SERVER_PATH)
	Checks.ordered(Specs.SERVER_PAIRS, server, SERVER_PATH)
	Checks.bands(server.tiers.bands, server.tiers.edges, `{SERVER_PATH}.tiers`)
	Checks.crowd(server.tiers.crowd, `{SERVER_PATH}.tiers.crowd`)
	Checks.aim(server)
	Checks.lyingShare(server)
	Checks.relay(server)
	Checks.underLoad(server)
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
    animation is required only where the shared table gives the slide
--]]

function Config.client(shared: Shared, client: ClientSettings)
	Checks.shared(shared)
	Walk.check(Specs.CLIENT, client, CLIENT_PATH)
	Checks.ordered(Specs.CLIENT_PAIRS, client, CLIENT_PATH)
	Checks.joints(client)

	if shared.step.slide ~= nil and client.animations.slide == nil then
		Walk.refuse(
			`{CLIENT_PATH}.animations.slide`,
			`{Walk.EXPECTED.animation}, since {SHARED_PATH}.step.slide is given`,
			nil
		)
	end
end

--[[
    The shared table's hash, which the server sends in its handshake: a
    32-bit FNV-1a over every value in it but its functions, walked in sorted
    key order, so two tables equal in every value hash alike however they
    were built, and a change to any value changes it
--]]

function Config.hash(shared: Shared): number
	local parts: { string } = {}
	Encode.value(shared, SHARED_PATH, parts)

	return Hash.text(table.concat(parts))
end

return Config
