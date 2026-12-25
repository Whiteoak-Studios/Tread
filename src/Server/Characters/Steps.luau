--[[
    The tick's stages that step the bodies: the decode of the Moves filed,
    each character's step with its look, ring and landings, the NPCs' step,
    a body's public state, and the landing callbacks a game connects
--]]

--!strict
--!native
local CharacterTypes = require(script.Parent.Parent.Config.Types.Characters)
local Command = require(script.Parent.Parent.Parent.Codec.Command)
local Commands = require(script.Parent.Parent.Commands)
local Connections = require(script.Parent.Parent.Connections)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Eye = require(script.Parent.Parent.Parent.Step.Eye)
local Guards = require(script.Parent.Guards)
local Hulls = require(script.Parent.Parent.Parent.Step.Hulls)
local NpcTypes = require(script.Parent.Parent.Config.Types.Npc)
local Npcs = require(script.Parent.Parent.Npcs)
local Public = require(script.Parent.Parent.Parent.Step.Public)
local Range = require(script.Parent.Parent.Range)
local Reports = require(script.Parent.Parent.Reports)
local Spectate = require(script.Parent.Parent.Spectate)
local State = require(script.Parent.Parent.Parent.Step.State)
local Step = require(script.Parent.Parent.Parent.Step)
local Store = require(script.Parent.Store)
local Taps = require(script.Parent.Parent.Taps)
local Teleport = require(script.Parent.Parent.Teleport)
local Types = require(script.Parent.Parent.Parent.Types)

local WRAP: number = Constants.U16_VALUES -- A wire tick and a command number are u16
local RECENT: number = Store.RECENT
local NUMBER_BYTES: number = Store.NUMBER_BYTES
local TICK_BYTES: number = Store.TICK_BYTES
local WAIT_BYTES: number = Store.WAIT_BYTES
local SIMULATE: string = "simulate" -- The stage a character's failed step is reported under

type Command = State.Command
type Connection = Connections.Connection
type InnerNpc = NpcTypes.Npc
type Key = CharacterTypes.Key
type Landed = CharacterTypes.Landed
type NpcSelf = CharacterTypes.Npc
type PublicState = Public.State
type Self = Types.Character
type Setup = CharacterTypes.Setup
type StepState = State.State
type Target = CharacterTypes.Target
type World = State.World

type Listener = { callback: Landed, connected: boolean }

local States: { [number]: StepState } = Store.states
local Stepped: { [number]: Command } = Store.stepped
local Publics: { [number]: PublicState } = Store.publics
local Versions: { [number]: number } = Store.versions
local Filled: { [number]: number } = Store.filled
local RecentNumbers: buffer = Store.recentNumbers
local RecentTicks: buffer = Store.recentTicks
local RecentWaits: buffer = Store.recentWaits
local RecentNext: buffer = Store.recentNext
local RecentHeld: buffer = Store.recentHeld
local Links: { [number]: Connection } = Store.links
local ByKey: { [Key]: Self } = Store.byKey
local NpcHandles: { [number]: NpcSelf } = Store.npcHandles
local PendingKeys: { [number]: Key } = Store.pendingKeys
local PendingCommands: { [number]: number } = Store.pendingCommands
local PendingAcknowledged: { [number]: number } = Store.pendingAcknowledged
local PendingReceived: { [number]: number } = Store.pendingReceived
local PendingDelays: { [number]: number } = Store.pendingDelays
local PendingWires: { [number]: { Command.Wire } } = Store.pendingWires
local PendingArrivals: { [number]: number } = Store.pendingArrivals

local LandedListeners: { Listener } = {} -- Replaced whole on a connect or a disconnect, so a landing's walk keeps it

-- A body's state before its step, put back when the step throws, and the state being stepped, nil outside a step
local Before: StepState = State.new()
local SteppingState: StepState? = nil
local CurrentSlot: number = 0 -- The slot being stepped, which a failed step's warning names

local Steps = {}

--[[
    The decode stage: every Move filed since the last one, in the order it
    arrived, handed to Commands for its character's connection, and the
    references to Volt's tables let go; then every teleport ready or timed
    out set down, so the tick's Moves before it are dropped with the queue

    @ tick | the simulation tick as the server counts it, unwrapped
--]]

function Steps.decode(tick: number)
	local world: World = Guards.running("Characters.decode").world
	world.tick = tick % WRAP
	world.clock = tick

	local count: number = Store.pendingCount
	Store.pendingCount = 0

	for index: number = 1, count do
		local key: Key = PendingKeys[index]
		local wires: { Command.Wire } = PendingWires[index]
		PendingKeys[index] = nil
		PendingWires[index] = nil

		local character: Self? = ByKey[key]
		if character then
			Commands.receive(
				Links[character._slot],
				PendingCommands[index],
				PendingAcknowledged[index],
				PendingReceived[index],
				PendingDelays[index],
				wires,
				PendingArrivals[index]
			)
		end
	end

	-- Filed afresh before the landings, and each landing again as it lands, so each depenetrates against the ones before
	Hulls.refresh(world)
	Teleport.run(tick)
end

-- Keeps a stepped command's number, tick and queue wait in its character's ring, over the oldest when it is full
local function remember(slot: number, number: number, tick: number, wait: number)
	local at: number = buffer.readu8(RecentNext, slot)
	local index: number = slot * RECENT + at

	buffer.writeu16(RecentNumbers, index * NUMBER_BYTES, number)
	buffer.writef64(RecentTicks, index * TICK_BYTES, tick)
	buffer.writef32(RecentWaits, index * WAIT_BYTES, wait)
	buffer.writeu8(RecentNext, slot, (at + 1) % RECENT)
	buffer.writeu8(RecentHeld, slot, math.min(buffer.readu8(RecentHeld, slot) + 1, RECENT))
end

-- Copies the look of a command a body stepped into the slot's own, so the record and the history read it later
local function keepLook(slot: number, command: Command)
	local look: Command = Stepped[slot]
	look.yaw = command.yaw
	look.pitch = command.pitch
	look.headYaw = command.headYaw
	look.headPitch = command.headPitch
end

--[[
    A body's public state, filled from its state at most once a step, with
    its cleared eye and its last command's look
--]]

local function fill(slot: number, setup: Setup): PublicState
	local public: PublicState = Publics[slot]
	local version: number = Versions[slot]
	if Filled[slot] == version then
		return public
	end

	local state: StepState = States[slot]
	local world: World = setup.world
	local look: Command = Stepped[slot]
	local direction: vector = Public.look(look.yaw, look.pitch, look.headYaw, look.headPitch, setup.headCone)

	Public.fill(public, state, world, Eye.clear(state, world), direction)
	Filled[slot] = version

	return public
end
Steps.fill = fill

-- Runs where a landing callback's error was raised, so its warning keeps the callback's stack
local function warnLanded(message: any)
	warn(`A landing callback threw, and the other callbacks still ran: {debug.traceback(tostring(message), 2)}`)
end

-- Tells every landing callback of a landing, each under its own xpcall, making no table
local function landed(target: Target, speed: number, material: Enum.Material, apex: number)
	local listeners: { Listener } = LandedListeners

	for index: number = 1, #listeners do
		local listener: Listener = listeners[index]
		if listener.connected then
			xpcall(listener.callback, warnLanded, target, speed, material, apex)
		end
	end
end

--[[
    What Npcs hands each NPC landing that counted, which reaches the landing
    callbacks with the NPC's handle
--]]

function Steps.npcLanded(inner: InnerNpc, speed: number)
	local npc: NpcSelf? = NpcHandles[inner.slot]
	if npc then
		local state: StepState = States[inner.slot]
		landed(npc, speed, state.groundMaterial, state.apex)
	end
end

--[[
    One character's step: its command or stand-in for the tick, kept for
    rewindFor, the game's pre-command hook, then the step against the live
    bodies, the range query and the landing and stuck reports
--]]

local function stepCharacter(character: Self, tick: number, wire: number, setup: Setup)
	local slot: number = character._slot
	local state: StepState = States[slot]
	local command: Command, standIn: boolean, wait: number = Commands.take(Links[slot], wire)

	remember(slot, command.number, tick, wait)
	setup.beforeCommand(character, command)

	-- The hook may have destroyed the character, which then takes no step
	if not character._live then
		return
	end

	State.copy(state, Before)
	SteppingState = state
	local speed: number, stuck: number? = Step.advance(state, command, setup.world)
	SteppingState = nil
	Hulls.moved(setup.world, state)

	keepLook(slot, command)
	Spectate.stepped(character.player, command)

	if Taps.observing then
		Taps.stepped(character.player, command)
	end

	Versions[slot] += 1
	Range.set(slot, state.position, character.player.Name)

	if stuck then
		Reports.fire(character.player, "stuck", stuck)
	end

	if speed > 0 then
		landed(character, speed, state.groundMaterial, state.apex)
	end

	if Taps.commanding and character._live then
		Taps.command(character, tick, command, standIn, fill(slot, setup))
	end
end

-- Runs where a character's step raised its error, so its warning keeps the stack
local function warnStep(message: any)
	local reason: string = debug.traceback(tostring(message), 2)
	warn(`The step of the character in slot {CurrentSlot} threw, and it was left unstepped for the tick: {reason}`)
end

--[[
    The simulate stage: each character in slot order, from a first slot
    that moves on by one each tick, each under its own xpcall, so one whose
    hook or rules throw is put back as it stood, reported as stage with its
    player, and every other character still steps
--]]

function Steps.simulate(tick: number)
	local setup: Setup = Guards.running("Characters.simulate")
	local wire: number = tick % WRAP
	setup.world.tick = wire
	setup.world.clock = tick
	Hulls.refresh(setup.world)

	local list: { Self } = Store.characterList
	local count: number = #list
	local first: number = tick % math.max(count, 1)

	for offset: number = 0, count - 1 do
		local character: Self = list[(first + offset) % count + 1]
		if character._live then
			CurrentSlot = character._slot
			SteppingState = nil

			if not xpcall(stepCharacter, warnStep, character, tick, wire, setup) then
				local state: StepState? = SteppingState
				if state then
					State.copy(Before, state)
					SteppingState = nil
					Hulls.moved(setup.world, state)
				end

				Reports.fire(character.player, "stage", SIMULATE)
			end
		end
	end
end

--[[
    The npcs stage: every awake NPC from its last command, each under the
    xpcall Npcs gives it, after every character has stepped
--]]

function Steps.npcs(tick: number)
	Npcs.step(tick % WRAP)

	for _, npc: NpcSelf in Store.npcList do
		if npc._live and npc._inner:isAwake() then
			Versions[npc._slot] += 1
		end
	end
end

-- A copy of a list with one value taken out
local function without<T>(list: { T }, value: T): { T }
	local kept: { T } = table.clone(list)
	local index: number? = table.find(kept, value)
	if index then
		table.remove(kept, index)
	end

	return kept
end

--[[
    Calls back on every landing that counted, a character's or an NPC's,
    with the target, its speed, the ground's material and the fall's apex.
    Returns the closure that disconnects the callback
--]]

function Steps.onLanded(callback: Landed): () -> ()
	if type(callback) ~= "function" then
		error(`server:onLanded takes a function, not a {typeof(callback)}`, 2)
	end

	local listener: Listener = { callback = callback, connected = true }
	local listeners: { Listener } = table.clone(LandedListeners)
	table.insert(listeners, listener)
	LandedListeners = listeners

	return function ()
		if listener.connected then
			listener.connected = false
			LandedListeners = without(LandedListeners, listener)
		end
	end
end

return Steps
