--[[
    The server's bodies and the handles a game holds on them: the members
    the server's handle, its stages and a dev bench call on this table, and
    the character's and the NPC's methods, merged from the files beside it
--]]

--!strict
--!native
local AntiEsp = require(script.Parent.AntiEsp)
local CharacterTypes = require(script.Parent.Config.Types.Characters)
local Command = require(script.Parent.Parent.Codec.Command)
local Commands = require(script.Parent.Commands)
local Connections = require(script.Parent.Connections)
local Constants = require(script.Parent.Parent.Constants)
local Ends = require(script.Ends)
local Engine = require(script.Parent.Parent.Step.Engine)
local FocusParts = require(script.FocusParts)
local Guards = require(script.Guards)
local Handles = require(script.Handles)
local History = require(script.Parent.History)
local NpcTypes = require(script.Parent.Config.Types.Npc)
local Npcs = require(script.Parent.Npcs)
local Orders = require(script.Orders)
local Owners = require(script.Owners)
local Platforms = require(script.Parent.Parent.Step.Platforms)
local Relay = require(script.Parent.Relay)
local Setters = require(script.Setters)
local Slots = require(script.Parent.Slots)
local State = require(script.Parent.Parent.Step.State)
local Store = require(script.Store)
local Taps = require(script.Parent.Taps)
local Types = require(script.Parent.Parent.Types)
local Views = require(script.Views)

local OWNER_ACK_BYTES: number = Constants.OWNER_ACK_BYTES -- An acknowledgment: OwnerState's command, tick and depth
local RIG: Slots.Rig = Store.RIG

type Command = State.Command
type Connection = Connections.Connection
type InnerNpc = NpcTypes.Npc
type Key = CharacterTypes.Key
type NpcFields = CharacterTypes.NpcFields
type NpcSelf = CharacterTypes.Npc
type Self = Types.Character
type Setup = CharacterTypes.Setup
type StepState = State.State
type Viewer = Relay.Viewer
type World = State.World

export type Character = Self
export type Npc = NpcSelf
export type Sleeper = Types.Sleeper
export type Target = CharacterTypes.Target
export type Landed = CharacterTypes.Landed
export type Sample = Types.Sample

local States: { [number]: StepState } = Store.states
local Stepped: { [number]: Command } = Store.stepped
local Departed: { [number]: boolean } = Store.departed
local ByKey: { [Key]: Self } = Store.byKey
local Owned: { [Self]: Connection } = Store.owned
local AckQueue: { Self } = Store.ackQueue
local AckBytes: buffer = Store.ackBytes
local Character = Handles.character
local Npc = Handles.npc

local OwnersTick: number? = nil -- The relay tick the owners' part last ran for, unwrapped, nil before the first

-- Each platform's place at the tick the history or the relay stage last ran, by its id
local PlatformPlaces: { [number]: vector } = {}

local AckData: buffer = buffer.create(OWNER_ACK_BYTES) -- The one buffer each acknowledgment is copied into to fire

local Characters = {}

--[[
    Builds an NPC in a slot with no player, its feet at the CFrame's
    position and facing along its look, awake on a command with no input
--]]

function Characters.createNpc(at: CFrame): NpcSelf
	local setup: Setup = Guards.running("server:createNpc")
	Guards.expect(at, "CFrame", "server:createNpc", "where to build the NPC")

	local look: Vector3 = at.LookVector
	local facing: number = math.atan2(-look.X, -look.Z)
	local inner: InnerNpc = Npcs.create(Engine.toVector(at.Position), facing)
	local slot: number = inner.slot
	local state: StepState = inner:getState()

	Store.fillBlocks(state, setup.layout)
	Slots.setEntry(slot, { kind = "Npc", rig = RIG })
	Store.claim(slot, state, facing)

	local fields: NpcFields = {
		_inner = inner,
		_slot = slot,
		_generation = inner.generation,
		_live = true,
		_destroyed = false,
	}
	local npc: NpcSelf = setmetatable(fields, Npc) :: any

	Store.setNpc(slot, npc, setup.world)

	return npc
end

--[[
    Sets whether a client whose check agrees with its OwnerState is sent an
    acknowledgment in its place from the next relay run, for a dev bench's
    before and after on one server. It starts as owner.checks gives it
--]]

function Characters.useChecks(on: boolean)
	if type(on) ~= "boolean" then
		error(`Characters.useChecks takes true or false, not {on}`, 2)
	end

	Store.checks = on
end

--[[
    Whether checks are on, for a dev bench's lines on its before and after
--]]

function Characters.checksOn(): boolean
	return Store.checks
end

--[[
    What Volt's Move listener hands over for a player or bot, kept for the
    next tick's decode stage, which hands each to Commands with the time it
    arrived, so its queue wait counts from then. A Move from one with no
    character is dropped
--]]

function Characters.file(
	key: Key,
	command: number,
	acknowledged: number,
	received: number,
	delay: number,
	wires: { Command.Wire }
)
	if ByKey[key] == nil then
		return
	end

	local index: number = Store.pendingCount + 1
	Store.pendingCount = index
	Store.pendingKeys[index] = key
	Store.pendingCommands[index] = command
	Store.pendingAcknowledged[index] = acknowledged
	Store.pendingReceived[index] = received
	Store.pendingDelays[index] = delay
	Store.pendingWires[index] = wires
	Store.pendingArrivals[index] = Commands.now()
end

--[[
    A player or bot left Tread's Volt scope: it is no viewer from now, its
    connection record, its relay view, its anti-ESP pairs and its focus part
    go, every spectate of it and its own end, and a character the game has
    not destroyed yet keeps stepping on stand-ins until it does
--]]

function Characters.leave(key: Key)
	local character: Self? = ByKey[key]
	if character then
		ByKey[key] = nil

		if character._live then
			Departed[character._slot] = true
		end

		if Connections.get(key) == Owned[character] then
			Connections.remove(key)
		end
	end

	Views.endSpectates(key)
	Relay.remove(key)
	AntiEsp.leave(key)

	if Taps.observing then
		Taps.leave(key)
	end

	FocusParts.leave(key)
end

-- Finds each registered platform's place at a simulation tick, unwrapped, forgetting the ones since removed
local function placePlatforms(world: World, tick: number)
	for id: number in PlatformPlaces do
		if world.platforms[id] == nil then
			PlatformPlaces[id] = nil
		end
	end

	for id: number in world.platforms do
		local at: vector? = Platforms.at(world, id, tick)
		if at then
			PlatformPlaces[id] = at
		end
	end
end

-- One body's sample, a rider's held in its platform's frame, which a platform removed this tick leaves unwritten
local function writeSample(slot: number, relayTick: number)
	local state: StepState = States[slot]
	local platform: number = state.platform
	if platform == 0 then
		History.write(slot, relayTick, state, Stepped[slot].pitch)

		return
	end

	local at: vector? = PlatformPlaces[platform]
	if at then
		History.write(slot, relayTick, state, Stepped[slot].pitch, at)
	end
end

--[[
    The history stage, on a relay tick: one sample for every character and
    every awake NPC, so an idle NPC's last sample answers for its idle time

    @ tick | the simulation tick as the server counts it, unwrapped, which places each platform
    @ relayTick | the relay tick it starts, unwrapped
--]]

function Characters.history(tick: number, relayTick: number)
	placePlatforms(Guards.running("Characters.history").world, tick)

	for _, character: Self in Store.characterList do
		if character._live then
			writeSample(character._slot, relayTick)
		end
	end

	for _, npc: NpcSelf in Store.npcList do
		if npc._live and npc._inner:isAwake() then
			writeSample(npc._slot, relayTick)
		end
	end
end

--[[
    The relay stage's owners' part, once a relay tick: each character whose
    player is still here samples its ping and sends its OwnerState, or
    queues its acknowledgment, and the moderators watching it and the taps
    get its whole OwnerState either way. A second call for the same relay
    tick sends nothing, and an acknowledgment still queued from an earlier
    tick is fired first

    @ relayTick | the relay tick as the server counts it, unwrapped
--]]

function Characters.sendOwners(relayTick: number)
	local setup: Setup = Guards.running("Characters.sendOwners")
	if relayTick == OwnersTick then
		return
	end

	-- Taken before any send, so after a send that throws no later call for the tick sends or samples again
	OwnersTick = relayTick

	-- Each queued acknowledgment's bytes sit at its slot, which this tick's own for the slot would write over
	if Store.ackCount > 0 then
		Characters.acks()
	end

	Owners.send(relayTick, setup)
end

--[[
    The relay stage, on a relay tick: the owners' part unless it already
    ran for the tick, then each character whose player is still here is a
    viewer, with its acknowledgments, its newest look and delay and the
    target it spectates, then the relay gives every viewer its blocks, with
    each platform's place at the tick for its riders, and a share of the
    focus parts moves

    @ relayTick | the relay tick as the server counts it, unwrapped
    @ tick | the simulation tick that starts it, unwrapped
--]]

function Characters.relay(relayTick: number, tick: number)
	local setup: Setup = Guards.running("Characters.relay")
	local since: number = Store.relayTick
	Store.relayTick = relayTick
	placePlatforms(setup.world, tick)
	Characters.sendOwners(relayTick)

	local viewers: { Viewer } = Owners.viewers()
	Relay.run(relayTick, viewers, Owners.states(), Stepped, PlatformPlaces)
	FocusParts.move(relayTick, since, setup.focusGroups)
end

--[[
    Fires every acknowledgment the owners' part queued, in order, through
    the same port as a full OwnerState, and empties the queue before the
    first fire, so a fire that throws loses the rest and never sends one
    twice. A character that ended or whose player left since it was queued
    is passed over, since its queue may wait out a flush that runs game code
--]]

function Characters.acks()
	local setup: Setup = Guards.running("Characters.acks")
	local count: number = Store.ackCount
	Store.ackCount = 0

	for index: number = 1, count do
		local character: Self = AckQueue[index]
		AckQueue[index] = nil

		local slot: number = character._slot
		if character._live and not Departed[slot] then
			buffer.copy(AckData, 0, AckBytes, slot * OWNER_ACK_BYTES, OWNER_ACK_BYTES)
			setup.sendOwner(character.player, AckData)
			Store.ownerAcks += 1
		end
	end
end

--[[
    A character's step state, its body's own table, which every step and
    teleport rewrites in place, for the dev bot harness to read where its
    body stands as a full OwnerState would carry it, with no public state's
    queries. It is the character's until it ends
--]]

function Characters.stateOf(character: Self): StepState
	return States[Handles.slotOf(character, "Characters.stateOf")]
end

local _: Types.CharacterSetters, _: Types.CharacterEnds = Setters, Ends
local _: typeof(Setters), _: typeof(Ends) = {} :: Types.CharacterSetters, {} :: Types.CharacterEnds
local _: CharacterTypes.NpcOrders = Orders
local _: typeof(Orders) = {} :: CharacterTypes.NpcOrders

-- Each handle's methods are defined in the files beside this one, and a name defined twice is a bug
local parts: { any } = { Setters, Ends }

for _, part in parts do
	for name: string, method in part do
		assert(Character[name] == nil, `Character.{name} is defined twice`)
		Character[name] = method
	end
end

local npcParts: { any } = { Orders }

for _, part in npcParts do
	for name: string, method in part do
		assert(Npc[name] == nil, `Npc.{name} is defined twice`)
		Npc[name] = method
	end
end

return Characters
