--[[
    The server handle's types: the key a character is for, what a report
    callback is handed, and the handle's instance type, its field and the
    methods each of its files defines, one part per file
--]]

--!strict
local CharacterTypes = require(script.Parent.Characters)
local State = require(script.Parent.Parent.Parent.Parent.Step.State)
local TapTypes = require(script.Parent.Taps)
local Teleport = require(script.Parent.Parent.Parent.Teleport)
local TickTypes = require(script.Parent.Tick)
local Types = require(script.Parent.Parent.Parent.Parent.Types)

type Bot = Types.Bot
type Changed = TapTypes.Changed
type Character = Types.Character
type Landed = CharacterTypes.Landed
type Npc = CharacterTypes.Npc
type Outfit = State.Values
type Platform = State.Platform
type Run = TickTypes.Run
type Sample = Types.Sample
type Sink = Types.Sink
type Sleeper = Types.Sleeper
type Stepped = TapTypes.Stepped
type Target = CharacterTypes.Target
type Teleported = Teleport.Teleported

export type Network = typeof(require(script.Parent.Parent.Parent.Parent.Network.Server))

-- A player or one of Volt's bots
export type Key = Player | Bot

-- What a report callback a game connects is handed
export type Report = (player: Key?, kind: string, measurement: number | string) -> ()

export type Fields = {
	_network: Network, -- Tread's own generated server module, required at start
}

-- The methods Server/init.luau defines: the stages a game adds, and the taps and signals it connects
export type Own = {
	addStage: (self: Server, name: string, after: string, run: Run) -> (),
	observe: (self: Server, viewer: Key, sink: Sink) -> () -> (),
	observeWithheld: (self: Server, viewer: Key, sink: Sink) -> () -> (),
	keyframe: (self: Server, viewer: Key) -> buffer,
	snapshot: (self: Server) -> buffer,
	onCommand: (self: Server, callback: Stepped) -> () -> (),
	onReliable: (self: Server, callback: Changed) -> () -> (),
	onReport: (self: Server, callback: Report) -> () -> (),
	onLanded: (self: Server, callback: Landed) -> () -> (),
	onTeleported: (self: Server, callback: Teleported) -> () -> (),
}

-- The methods Server/Bodies.luau defines
export type Bodies = {
	create: (self: Server, player: Key, at: CFrame) -> Character,
	createNpc: (self: Server, at: CFrame) -> Npc,
	createSleeper: (self: Server, at: CFrame, outfit: Outfit) -> Sleeper?,
	getAll: (self: Server) -> { Target },
	near: (self: Server, at: Vector3, range: number) -> { string },
	npcsNear: (self: Server, at: Vector3, range: number) -> { Npc },
	occlusionChanged: (self: Server, oldBounds: Types.OcclusionBounds?, newBounds: Types.OcclusionBounds?) -> (),
	overlaps: (self: Server, cframe: CFrame, size: Vector3) -> boolean,
	sampleAt: (self: Server, target: Target, renderTime: number, commandTime: number?) -> Sample?,
	rewindFor: (self: Server, player: Key, command: number, renderTime: number) -> (number, boolean),
	addLadder: (self: Server, cframe: CFrame, size: Vector3) -> () -> (),
	addPlatform: (self: Server, platform: Platform) -> () -> (),
	callPlatform: (self: Server, id: number) -> (),
	setGravity: (self: Server, gravity: number) -> (),
	spectate: (self: Server, moderator: Key, target: Character?) -> (),
	spectatorsOf: (self: Server, player: Key) -> { Player },
	viewersOf: (self: Server, target: Target) -> { Player },
	reportShotNear: (self: Server, shooter: Key, viewer: Key) -> (),
}

-- The method Server/Stats.luau defines
export type Stats = {
	stats: (self: Server) -> { [string]: any },
}

export type Server = Fields & Own & Bodies & Stats

return {}
