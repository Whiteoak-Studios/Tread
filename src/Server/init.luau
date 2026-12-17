--[[
    The server handle a game starts Tread's server with: its start, the
    stages a game adds, the taps and signals it connects, and the members
    of every other concern, merged on from the files beside it
--]]

--!strict
local Server = {}
Server.__index = Server

local Workspace = game:GetService("Workspace")

local AntiEsp = require(script.AntiEsp)
local Bodies = require(script.Bodies)
local Characters = require(script.Characters)
local Commands = require(script.Commands)
local Config = require(script.Parent.Config)
local Connections = require(script.Connections)
local Constants = require(script.Parent.Constants)
local Endpoints = require(script.Endpoints)
local Fields = require(script.Parent.Codec.Fields)
local History = require(script.History)
local Keyframe = require(script.Parent.Codec.Keyframe)
local Npcs = require(script.Npcs)
local Relay = require(script.Relay)
local Reports = require(script.Reports)
local ServerTypes = require(script.Config.Types.Server)
local Slots = require(script.Slots)
local Spawns = require(script.Characters.Spawns)
local Stages = require(script.Stages)
local State = require(script.Parent.Step.State)
local Stats = require(script.Stats)
local Steps = require(script.Characters.Steps)
local Store = require(script.Store)
local Taps = require(script.Taps)
local Teleport = require(script.Teleport)
local Tick = require(script.Tick)
local Types = require(script.Parent.Types)

local TICK_WRAP: number = Store.TICK_WRAP
local RAGDOLL_GROUP: string = Constants.RAGDOLL_GROUP

type Changed = Taps.Changed
type Fields = ServerTypes.Fields
type Key = ServerTypes.Key
type Landed = Characters.Landed
type Layout = Fields.Layout
type Network = ServerTypes.Network
type PlatformEntry = State.PlatformEntry
type Report = ServerTypes.Report
type Run = Tick.Run
type Self = ServerTypes.Server
type ServerSettings = Config.ServerSettings
type Shared = Config.Shared
type Sink = Types.Sink
type Stepped = Taps.Stepped
type Teleported = Teleport.Teleported

local Started: boolean = false

-- os.clock read through this file's own environment at each call, the one clock every file of the handle times by
local function clock(): number
	return os.clock()
end

--[[
    Registers the collision group every client's ragdolls share and sets it
    never to collide with itself, which only the server may do. A failure
    warns and the start goes on, with ragdolls colliding with themselves
--]]

local function groupRagdolls()
	local made: boolean, problem: unknown = pcall(function ()
		if not Workspace:IsCollisionGroupRegistered(RAGDOLL_GROUP) then
			Workspace:RegisterCollisionGroup(RAGDOLL_GROUP)
		end

		Workspace:CollisionGroupSetCollidable(RAGDOLL_GROUP, RAGDOLL_GROUP, false)
	end)

	if not made then
		local reason: string = `the {RAGDOLL_GROUP} collision group could not be set up: {problem}`
		warn(`Ragdolls collide with themselves, since {reason}`)
	end
end

--- Starts Tread's server with the game's shared table and server settings,
--- checking both first and erroring on the first key missing or wrong. It
--- binds Tread's own Volt endpoints at the rates the settings give,
--- registers the collision group the clients' ragdolls share, starts the
--- tick on Heartbeat and returns the server handle. It runs once a
--- server, requires Tread's generated server module only inside it, and
--- never yields
--- @function start
--- @within Server
--- @param shared Shared
--- @param server ServerSettings
--- @return Server

function Server.start(shared: Shared, server: ServerSettings): Self
	if Started then
		error("Server.start runs once a server, and it has already run", 2)
	end

	Config.server(shared, server)
	local layout: Layout = Fields.compile(shared.fields)

	local network: Network = require(script.Parent.Network.Server)
	Endpoints.bindRates(network, server)

	Started = true
	Store.clock = clock
	groupRagdolls()

	Slots.start(server.slots.reserve)
	Connections.start(server.rewind.rttSmoothing, server.bots)
	Commands.start(shared, layout)
	History.start(shared, server)

	Endpoints.startSends(network, shared, server, layout)

	-- The frame caps, each off while its key is left out, set once here, since each relay setter starts the far rate's
	-- count afresh. Relay.start reads neither of the relay's, and the far rate under load needs a budget set first
	local npcBudget: number? = server.npcs.budget
	if npcBudget ~= nil then
		Npcs.setBudget(npcBudget)
	end

	AntiEsp.useWhole(server.antiEsp.whole == true)

	local relay: typeof(server.relay) = server.relay
	if relay and relay.budget ~= nil then
		Relay.setBudget(relay.budget)
	end

	local underLoad: Config.UnderLoad? = server.tiers.underLoad
	if underLoad then
		Relay.setUnderLoad(underLoad)
	end

	Taps.start({ layout = layout, reason = AntiEsp.reason, wearing = Relay.wearing })

	local hash: number = Config.hash(shared)
	Endpoints.listen(network, hash)
	Stages.start(network, shared, server)

	local fields: Fields = {
		_network = network,
	}

	return setmetatable(fields, Server) :: any
end

--- Adds a game stage to every tick from the next, directly after the stage
--- named after, whose run gets the tick as the server counts it. It runs
--- under a pcall of its own, and an error is reported as stage with its name
--- @method addStage
--- @within Server
--- @param name string
--- @param after string
--- @param run (tick: number) -> ()

function Server.addStage(self: Self, name: string, after: string, run: Run)
	Tick.addStage(name, after, run)
end

--- Tap 1: calls the sink after each relay run, after relevancy, the bands,
--- the allocator and anti-ESP, with the run's relay tick and a frame of
--- every block the relay sent the viewer in it, a spectating moderator's
--- copies of its target's included, each record's 3-bit send reason, and
--- the viewer's OwnerState while it owns a character, with its view lag
--- and the looks it stepped since the last frame. A relay tick whose relay
--- run is skipped, on a catch-up Heartbeat or as a spread tick a later tick
--- came due over, gives no frame. Each sink runs under its own xpcall and
--- must not yield, and one whose viewer leaves is called no more. Returns
--- the closure that disconnects the sink
--- @method observe
--- @within Server
--- @param viewer Player | Bot
--- @param sink (tick: number, records: buffer) -> ()
--- @return () -> ()

function Server.observe(self: Self, viewer: Key, sink: Sink): () -> ()
	return Taps.observe(viewer, sink)
end

--- Tap 5: calls the sink after each relay run with a frame of the
--- withheld blocks the relay sent the moderators spectating the viewer:
--- the culled players anti-ESP held back from it, never an Invisible or
--- Parked one, with the look entries those blocks carry and each record's
--- reason. While no one spectates the viewer each frame holds no block,
--- and a relay tick whose relay run is skipped, on a catch-up Heartbeat or
--- as a spread tick a later tick came due over, gives no frame. Returns the
--- closure that disconnects the sink
--- @method observeWithheld
--- @within Server
--- @param viewer Player | Bot
--- @param sink (tick: number, records: buffer) -> ()
--- @return () -> ()

function Server.observeWithheld(self: Self, viewer: Key, sink: Sink): () -> ()
	return Taps.observeWithheld(viewer, sink)
end

--- Tap 6: everything a viewer is sent now, as one buffer a clip ring
--- starts from, with the latest call of every platform called and the
--- gravity in force, ending with the view's own character with its look
--- and held item. A spectating moderator is sent its target's view, so its
--- keyframe holds the target's characters, the target's own character
--- and, marked withheld, the looks of those withheld from the target
--- @method keyframe
--- @within Server
--- @param viewer Player | Bot
--- @return buffer

function Server.keyframe(self: Self, viewer: Key): buffer
	local called: { Keyframe.Platform } = {}
	for id: number, entry: PlatformEntry in Spawns.platforms() do
		local latest: number? = entry.calledAt
		if latest ~= nil then
			table.insert(called, { id = id, tick = latest % TICK_WRAP })
		end
	end

	return Relay.keyframe(viewer, called, Store.gravity)
end

--- Tap 4's snapshot: every taken slot with its generation, kind, rig
--- mode, look and held item, the whole state onReliable reports changes
--- to, in a new buffer
--- @method snapshot
--- @within Server
--- @return buffer

function Server.snapshot(self: Self): buffer
	return Taps.snapshot()
end

--- Taps 2 and 3: calls back with every command a character steps, a
--- stand-in included, with the simulation tick it ran on, the base look at
--- full precision, and the state the step produced, its cleared eye, root,
--- velocity and epoch among it. The command and the state are valid during
--- the call. Returns the closure that disconnects the callback
--- @method onCommand
--- @within Server
--- @param callback (character: Character, tick: number, command: Command, isStandIn: boolean, state: State) -> ()
--- @return () -> ()

function Server.onCommand(self: Self, callback: Stepped): () -> ()
	return Taps.onCommand(callback)
end

--- Tap 4: calls back with every change to the state a snapshot holds: a
--- slot taken, changed or freed, a look or a held item within a life, and
--- a death, each with its value before it. Returns the closure that
--- disconnects the callback
--- @method onReliable
--- @within Server
--- @param callback (change: Change) -> ()
--- @return () -> ()

function Server.onReliable(self: Self, callback: Changed): () -> ()
	return Taps.onReliable(callback)
end

--- Calls back on every report Tread raises, with the player or bot it is
--- about, nil for an NPC or the server itself, its kind and its measurement.
--- Returns the closure that disconnects the callback
--- @method onReport
--- @within Server
--- @param callback (player: (Player | Bot)?, kind: string, measurement: number | string) -> ()
--- @return () -> ()

function Server.onReport(self: Self, callback: Report): () -> ()
	return Reports.connect(callback)
end

--- Calls back on every landing that counted, a character's or an NPC's,
--- with the target, the speed it met the ground at, the ground's material,
--- water for a landing in water, and the fall's apex. Returns the closure
--- that disconnects the callback
--- @method onLanded
--- @within Server
--- @param callback (target: Target, speed: number, material: Enum.Material, apex: number) -> ()
--- @return () -> ()

function Server.onLanded(self: Self, callback: Landed): () -> ()
	return Steps.onLanded(callback)
end

--- Calls back once a teleport has set a character down, with the
--- character, each callback under its own xpcall. Returns the closure that
--- disconnects the callback
--- @method onTeleported
--- @within Server
--- @param callback (character: Character) -> ()
--- @return () -> ()

function Server.onTeleported(self: Self, callback: Teleported): () -> ()
	return Teleport.onTeleported(callback)
end

local _: ServerTypes.Own, _: ServerTypes.Bodies, _: ServerTypes.Stats = Server, Bodies, Stats
local _: typeof(Bodies), _: typeof(Stats) = {} :: ServerTypes.Bodies, {} :: ServerTypes.Stats

-- Each other concern's methods are defined in one file beside this one, and a name defined twice is a bug
local parts: { any } = { Bodies, Stats }

for _, part in parts do
	for name: string, method in part do
		assert(Server[name] == nil, `Server.{name} is defined twice`)
		Server[name] = method
	end
end

return Server
