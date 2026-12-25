--[[
    The server handle's members on bodies and the world: the characters,
    NPCs and sleepers a game builds, the queries and rewinds of its hit
    tests, its ladders, platforms and gravity, and its spectates
--]]

--!strict
local Bodies = {}

local Workspace = game:GetService("Workspace")

local AntiEsp = require(script.Parent.AntiEsp)
local Characters = require(script.Parent.Characters)
local Owners = require(script.Parent.Characters.Owners)
local Queries = require(script.Parent.Characters.Queries)
local ServerTypes = require(script.Parent.Config.Types.Server)
local Spawns = require(script.Parent.Characters.Spawns)
local Spectate = require(script.Parent.Spectate)
local State = require(script.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Tick = require(script.Parent.Tick)
local Types = require(script.Parent.Parent.Types)
local Views = require(script.Parent.Characters.Views)

local TICK_WRAP: number = Store.TICK_WRAP

type Character = Characters.Character
type Key = ServerTypes.Key
type Npc = Characters.Npc
type OcclusionBounds = Types.OcclusionBounds
type Outfit = State.Values
type Platform = State.Platform
type Sample = Characters.Sample
type Self = ServerTypes.Server
type Sleeper = Characters.Sleeper
type Target = Characters.Target

local Joined: { Key } = Store.joined

--- Builds a character in a free slot for a player or one of Volt's bots,
--- whose server must give bots.rtt, its feet at the CFrame's position and
--- facing along its look. Errors, naming the held-back count, when no slot
--- is free
--- @method create
--- @within Server
--- @param player Player | Bot
--- @param at CFrame
--- @return Character

function Bodies.create(self: Self, player: Key, at: CFrame): Character
	return Spawns.create(player, at)
end

--- Builds an NPC body in a slot with no player, awake, its feet at the
--- CFrame's position and facing along its look
--- @method createNpc
--- @within Server
--- @param at CFrame
--- @return Npc

function Bodies.createNpc(self: Self, at: CFrame): Npc
	return Characters.createNpc(at)
end

--- Builds a sleeper lying at the CFrame's position along its look,
--- wearing the look given, for the game's rebuild of its sleepers at boot.
--- Past the sleepers' share it builds none, gives nil and reports sleep
--- @method createSleeper
--- @within Server
--- @param at CFrame
--- @param outfit Outfit
--- @return Sleeper?

function Bodies.createSleeper(self: Self, at: CFrame, outfit: Outfit): Sleeper?
	return Spawns.createSleeper(at, outfit)
end

--- Every live character, NPC and sleeper, in a list of its own
--- @method getAll
--- @within Server
--- @return { Target }

function Bodies.getAll(self: Self): { Target }
	return Queries.getAll()
end

--- The names of the players, and of the bots, whose characters stand within
--- range of a point, the edge included
--- @method near
--- @within Server
--- @param at Vector3
--- @param range number
--- @return { string }

function Bodies.near(self: Self, at: Vector3, range: number): { string }
	return Queries.near(at, range)
end

--- The NPCs within range of a point, the edge included
--- @method npcsNear
--- @within Server
--- @param at Vector3
--- @param range number
--- @return { Npc }

function Bodies.npcsNear(self: Self, at: Vector3, range: number): { Npc }
	return Queries.npcsNear(at, range)
end

--- Reports an authoritative change to cover, with nil for a missing box or both nil to recheck all pairs.
--- @method occlusionChanged
--- @within Server
--- @param oldBounds OcclusionBounds?
--- @param newBounds OcclusionBounds?
function Bodies.occlusionChanged(self: Self, oldBounds: OcclusionBounds?, newBounds: OcclusionBounds?)
	AntiEsp.occlusionChanged(oldBounds, newBounds)
end

--- Whether a box overlaps the hull of any live character or NPC, for the
--- game's placement and door checks
--- @method overlaps
--- @within Server
--- @param cframe CFrame
--- @param size Vector3
--- @return boolean

function Bodies.overlaps(self: Self, cframe: CFrame, size: Vector3): boolean
	return Queries.overlaps(cframe, size)
end

--- The history read for a hit test: the target at a render time in relay
--- ticks, its hit shapes placed, or nil for a time the history no longer
--- holds, one spent in Noclip or Parked, or a target ended. A sleeper
--- answers with its lying shapes, along its fall after a move. The command
--- time, the shot's simulation tick with its fraction, places a platform
--- rider where the platform stood then, and with none the render time
--- does. The sample is the target's own table, which its next read rewrites
--- @method sampleAt
--- @within Server
--- @param target Target
--- @param renderTime number
--- @param commandTime number?
--- @return Sample?

function Bodies.sampleAt(self: Self, target: Target, renderTime: number, commandTime: number?): Sample?
	if commandTime ~= nil and type(commandTime) ~= "number" then
		error(
			`server:sampleAt takes the command time as a number of simulation ticks or nil, not a {typeof(commandTime)}`,
			2
		)
	end

	return Queries.sampleAt(target, renderTime, commandTime)
end

--- The render time a shot rewinds to and whether its claimed time was
--- inside the band, from the command the shot rode in, one of the last 8
--- its character stepped, and the claimed render time in relay ticks with
--- its fraction, whose whole ticks may be their low 16 bits. A claim outside
--- the band is reported as band with its offset
--- @method rewindFor
--- @within Server
--- @param player Player | Bot
--- @param command number
--- @param renderTime number
--- @return number
--- @return boolean

function Bodies.rewindFor(self: Self, player: Key, command: number, renderTime: number): (number, boolean)
	return Owners.rewindFor(player, command, renderTime)
end

--- Registers a ladder and gives back the closure that removes it
--- @method addLadder
--- @within Server
--- @param cframe CFrame
--- @param size Vector3
--- @return () -> ()

function Bodies.addLadder(self: Self, cframe: CFrame, size: Vector3): () -> ()
	return Spawns.addLadder(cframe, size)
end

--- Registers a moving platform, whose boxes every body's step meets where
--- its path puts it on the tick, and gives back the closure that removes
--- it. The client registers the same platform with its model
--- @method addPlatform
--- @within Server
--- @param platform Platform
--- @return () -> ()

function Bodies.addPlatform(self: Self, platform: Platform): () -> ()
	return Spawns.addPlatform(platform)
end

--- Calls a registered platform, so its path runs from the next tick, and
--- tells every joined player, whose prediction and drawing time the path
--- from the same tick
--- @method callPlatform
--- @within Server
--- @param id number

function Bodies.callPlatform(self: Self, id: number)
	local ran: number = Tick.counts()
	local tick: number = ran + 1

	Spawns.callPlatform(id, tick)
	self._network.Platform.fireList(Joined, id, tick % TICK_WRAP)
end

--- Changes Tread's gravity, studs/s², from the next tick: every body the
--- server steps, every joined player's prediction and drawing from that
--- tick, every player who joins later, and Workspace.Gravity on the
--- server, which its clients take from it. A moved sleeper's fall takes
--- the gravity in force at each moment it is sampled or drawn, so a change
--- during it moves the body to where the new value puts it. Errors,
--- changing and sending nothing, on anything but a finite number above 0
--- @method setGravity
--- @within Server
--- @param gravity number

function Bodies.setGravity(self: Self, gravity: number)
	if type(gravity) ~= "number" or not (gravity > 0) or gravity == math.huge then
		error(`server:setGravity takes a gravity in studs/s² that is a finite number above 0, not {gravity}`, 2)
	end

	local ran: number = Tick.counts()
	local tick: number = ran + 1

	Spawns.setGravity(gravity, tick)
	Workspace.Gravity = gravity
	Store.gravity = gravity
	Store.gravityTick = tick

	self._network.Gravity.fireList(Joined, gravity, tick % TICK_WRAP)
end

--- Starts a moderator spectating a target's character, switches it to a
--- new one, or with nil ends it, after the game's own moderator check. The
--- moderator must have a character, which the game parks, and a target
--- takes at most 31 watchers
--- @method spectate
--- @within Server
--- @param moderator Player
--- @param target Character?

function Bodies.spectate(self: Self, moderator: Key, target: Character?)
	Views.spectate(moderator, target)
end

--- The moderators spectating a player, in a list of their own
--- @method spectatorsOf
--- @within Server
--- @param player Player
--- @return { Player }

function Bodies.spectatorsOf(self: Self, player: Key): { Player }
	return Spectate.spectatorsOf(player)
end

--- The players currently sent a target, with the moderators spectating
--- each of them, so a cue attached to it reaches every screen that shows it
--- @method viewersOf
--- @within Server
--- @param target Target
--- @return { Player }

function Bodies.viewersOf(self: Self, target: Target): { Player }
	return Views.viewersOf(target)
end

--- A shooter's bullet passed near a viewer, which raises the rate the
--- viewer is sent the shooter at for a time
--- @method reportShotNear
--- @within Server
--- @param shooter Player | Bot
--- @param viewer Player | Bot

function Bodies.reportShotNear(self: Self, shooter: Key, viewer: Key)
	Views.reportShotNear(shooter, viewer)
end

return Bodies
