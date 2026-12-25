--[[
    The bodies' start and what a game adds to the server's world: the world
    itself with what steps on it, a player's character, a sleeper, and the
    ladders, platforms and gravity every body's step meets
--]]

--!strict
--!native
local Workspace = game:GetService("Workspace")

local AntiEsp = require(script.Parent.Parent.AntiEsp)
local CharacterTypes = require(script.Parent.Parent.Config.Types.Characters)
local Collide = require(script.Parent.Parent.Parent.Step.Collide)
local Config = require(script.Parent.Parent.Parent.Config)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Engine = require(script.Parent.Parent.Parent.Step.Engine)
local Fields = require(script.Parent.Parent.Parent.Codec.Fields)
local Guards = require(script.Parent.Guards)
local Handles = require(script.Parent.Handles)
local Hulls = require(script.Parent.Parent.Parent.Step.Hulls)
local Math = require(script.Parent.Parent.Parent.Step.Math)
local Npcs = require(script.Parent.Parent.Npcs)
local Platforms = require(script.Parent.Parent.Parent.Step.Platforms)
local Relay = require(script.Parent.Parent.Relay)
local Reports = require(script.Parent.Parent.Reports)
local Sleepers = require(script.Parent.Parent.Sleepers)
local Slots = require(script.Parent.Parent.Slots)
local State = require(script.Parent.Parent.Parent.Step.State)
local Steps = require(script.Parent.Steps)
local Store = require(script.Parent.Store)
local Teleport = require(script.Parent.Parent.Teleport)
local Types = require(script.Parent.Parent.Parent.Types)
local World = require(script.Parent.Parent.Parent.Step.World)

local RIG: Slots.Rig = Store.RIG
local FOCUS_RATE: number = 5 -- Hz each player's focus part is moved at, a share of the parts each relay tick
local FOCUS_HOLDER: string = "TreadFocus" -- The server-only Camera every focus part sits under
local ANGLE_STEPS: number = Constants.ANGLE_STEPS
local YAW_SCALE: number = Constants.YAW_SCALE -- Steps a radian of facing, as OwnerState writes it

type Collision = State.Collision
type Entry = Fields.Entry
type Key = CharacterTypes.Key
type Layout = Fields.Layout
type Platform = State.Platform
type PlatformEntry = State.PlatformEntry
type Self = Types.Character
type SendDeath = CharacterTypes.SendDeath
type ServerSettings = Config.ServerSettings
type Setup = CharacterTypes.Setup
type Shared = Config.Shared
type SleeperSelf = Types.Sleeper
type StepState = State.State
type Values = State.Values
type World = State.World

-- What the server handle starts the bodies with: the game's checked tables, their compiled declarations, the
-- function that fires an OwnerState to its owner, which counts what it sends, the one that fires a death, and the one
-- that fires a landed teleport's facing, in OwnerState's steps, to the character's player
type Context = {
	shared: Shared,
	server: ServerSettings,
	layout: Layout,
	sendOwner: (key: Key, data: buffer) -> (),
	sendDeath: SendDeath,
	sendTeleported: (player: Player, facing: number) -> (),
}

local States: { [number]: StepState } = Store.states
local Versions: { [number]: number } = Store.versions
local Departed: { [number]: boolean } = Store.departed

local LookScratch: buffer = buffer.create(Constants.MAX_LOOK) -- A sleeper's look is packed here, before it takes a slot

local Spawns = {}

--[[
    Starts the bodies with the game's tables: the world on the game's own
    four collision functions or on engine casts over its include list, the
    sleepers, the NPCs and the teleports on that world, anti-ESP on its
    include list over the bodies' states, and the Camera the focus parts sit
    under. It runs once, after the slot table, the intake and the history
    start and before the first body
--]]

function Spawns.start(context: Context)
	if Store.running then
		error("Characters.start runs once, and it has already run", 2)
	end

	local shared: Shared = context.shared
	local server: ServerSettings = context.server
	local layout: Layout = context.layout
	local collision: Collision = Engine.casts(shared.collision)
	-- AntiEsp.start composes both native paths with the same optional heightfield query
	local blocked: (origin: vector, direction: vector) -> boolean = Engine.occlusion(server.antiEsp.include)
	local occluder: (origin: vector, direction: vector) -> Instance? = Engine.occluder(server.antiEsp.include)

	local world: World =
		World.new(shared.step, shared.rates.simulation, collision, shared.water, shared.rules, true, shared.hitShapes)
	Hulls.createGrid(world)

	local serverFields: { [string]: Entry } = {}
	for _, entry: Entry in layout.server.entries do
		serverFields[entry.name] = entry
	end

	-- Never the Workspace's CurrentCamera, so it and the parts under it stay on the server
	local holder: Camera = Instance.new("Camera")
	holder.Name = FOCUS_HOLDER
	holder.Parent = Workspace

	Store.running = {
		world = world,
		layout = layout,
		limits = { lean = shared.step.lean, headCone = shared.step.headCone },
		headCone = shared.step.headCone,
		beforeCommand = server.beforeCommand,
		sendOwner = context.sendOwner,
		sendDeath = context.sendDeath,
		simulationRate = shared.rates.simulation,
		relayRate = shared.rates.relay,
		focusGroups = math.max(math.round(shared.rates.relay / FOCUS_RATE), 1),
		focusHolder = holder,
		bots = server.bots ~= nil,
		serverFields = serverFields,
		held = layout.held,
	}

	local owner: { read checks: boolean? }? = server.owner
	Store.checks = owner ~= nil and owner.checks == true

	Sleepers.start(shared, world)
	Npcs.start(world, Steps.npcLanded)
	Teleport.start({ shared = shared, server = server }, world)
	AntiEsp.start({ shared = shared, server = server }, world, States, blocked, occluder)

	local sendTeleported: (player: Player, facing: number) -> () = context.sendTeleported

	-- Connected before any game callback can be, and lives as long as the server, so a game's callback finds the
	-- landed body filed in the hull grid, and a getState read refills from it. The landed facing goes to the
	-- character's own player, which no bot is, since nothing on a bot turns a camera
	Teleport.onTeleported(function (character: Self)
		local slot: number = character._slot
		local state: StepState = States[slot]
		Hulls.moved(world, state)
		Versions[slot] += 1
		AntiEsp.moved(slot)

		local player: Key = character.player
		if typeof(player) == "Instance" and not Departed[slot] then
			sendTeleported(player :: Player, math.round(state.facing * YAW_SCALE) % ANGLE_STEPS)
		end
	end)
end

--[[
    Builds a character for a player or one of Volt's bots in a free slot,
    its feet at the CFrame's position and facing along its look, after the
    exact depenetration a spawn runs, which reports a body no spot frees as
    stuck. Errors, naming the held-back count, when no slot is free
--]]

function Spawns.create(key: Key, at: CFrame): Self
	local setup: Setup = Guards.running("server:create")
	local world: World = setup.world
	local player: Player? = Guards.ownerOf(key, "server:create", setup)
	local position: vector, facing: number = Guards.placeOf(at, "server:create", "where to build the character")

	local state: StepState = State.new()
	state.position = position
	state.facing = facing
	state.apex = position.y
	state.groundHeight = position.y
	state.eyeHeight = Math.quantizeEye(world.settings.eyeStanding)
	Store.fillBlocks(state, setup.layout)

	-- Before the slot is taken, so a game collision function that throws here holds no slot
	Hulls.refresh(world)
	local stuck: number? = Collide.depenetrate(state, world, true)

	local slot: number?, generation: number? = Slots.take("Player")
	if slot == nil or generation == nil then
		error("No slot was free for a player", 2)
	end

	Slots.setEntry(slot, { kind = "Player", rig = RIG, player = player })
	local character: Self = Handles.enlist(key, player, slot, generation, state, setup)

	if stuck then
		Reports.fire(key, "stuck", stuck)
	end

	return character
end

--[[
    Builds a sleeper lying at the CFrame's position along its look, wearing
    the look given, for the game's rebuild of its sleepers at boot. Past the
    sleepers' share it builds none, gives nil and reports sleep with the
    sleepers held
--]]

function Spawns.createSleeper(at: CFrame, outfit: Values): SleeperSelf?
	local setup: Setup = Guards.running("server:createSleeper")
	local position: vector, facing: number = Guards.placeOf(at, "server:createSleeper", "where to lay the sleeper")
	Guards.expect(outfit, "table", "server:createSleeper", "the sleeper's look")

	-- Packed once to check it, so a look its declarations don't hold is refused before a slot is taken
	Fields.write(setup.layout.slot, outfit, LookScratch, 0)

	local slot: number?, generation: number?, state: StepState? = Sleepers.create("Sleeper", position, facing)
	if slot == nil or generation == nil or state == nil then
		Reports.fire(nil, "sleep", Slots.count("Sleeper"))

		return nil
	end

	Store.claim(slot, state, facing)
	Relay.setLook(slot, outfit)
	Store.keepOutfit(slot, outfit)

	return Handles.rest(slot, generation)
end

--[[
    Registers a ladder in the server's world and gives back the closure
    that removes it
--]]

function Spawns.addLadder(cframe: CFrame, size: Vector3): () -> ()
	local setup: Setup = Guards.running("server:addLadder")
	Guards.expect(cframe, "CFrame", "server:addLadder", "the ladder's CFrame")
	Guards.expect(size, "Vector3", "server:addLadder", "the ladder's size")

	return World.addLadder(setup.world, cframe, size)
end

--[[
    Registers a moving platform in the server's world, whose boxes every
    body's step meets where its path puts it on the tick, and gives back the
    closure that removes it
--]]

function Spawns.addPlatform(platform: Platform): () -> ()
	return Platforms.add(Guards.running("server:addPlatform").world, platform)
end

--[[
    Calls a registered platform on a simulation tick, unwrapped, so its path
    runs from that tick
--]]

function Spawns.callPlatform(id: number, tick: number)
	Platforms.call(Guards.running("server:callPlatform").world, id, tick)
end

--[[
    Changes the server's gravity from a simulation tick, unwrapped, so every
    body steps the ticks from it under the new value
--]]

function Spawns.setGravity(gravity: number, tick: number)
	World.setGravity(Guards.running("server:setGravity").world, gravity, tick)
end

--[[
    Every registered platform by its id, the world's own table, with the two
    calls each keeps, for a join and a keyframe to read and leave as it is
--]]

function Spawns.platforms(): { [number]: PlatformEntry }
	return Guards.running("Characters.platforms").world.platforms
end

return Spawns
