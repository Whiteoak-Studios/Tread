--[[
    The server's bodies by slot, as every Characters file reads and writes
    them: each slot's state, look and connection, the handles of each kind
    with the lists the stages walk, and the scalars two files share
--]]

--!strict
--!native
local CharacterTypes = require(script.Parent.Parent.Config.Types.Characters)
local Command = require(script.Parent.Parent.Parent.Codec.Command)
local Connections = require(script.Parent.Parent.Connections)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Fields = require(script.Parent.Parent.Parent.Codec.Fields)
local Public = require(script.Parent.Parent.Parent.Step.Public)
local Relay = require(script.Parent.Parent.Relay)
local Slots = require(script.Parent.Parent.Slots)
local State = require(script.Parent.Parent.Parent.Step.State)
local Types = require(script.Parent.Parent.Parent.Types)
local World = require(script.Parent.Parent.Parent.Step.World)

local SLOTS: number = Constants.SLOTS
local RECENT: number = 8 -- The stepped commands a character keeps for rewindFor, each with its tick and queue wait
local NUMBER_BYTES: number = 2 -- A kept command's number, a u16
local TICK_BYTES: number = 8 -- Its tick, unwrapped, an f64
local WAIT_BYTES: number = 4 -- Its queue wait in simulation ticks with their fraction, an f32
local OWNER_ACK_BYTES: number = Constants.OWNER_ACK_BYTES -- An acknowledgment: OwnerState's command, tick and depth
local RIG: Slots.Rig = "A" -- The rig mode every body is drawn with

type Character = Types.Character
type Command = State.Command
type Connection = Connections.Connection
type Entry = Fields.Entry
type Key = CharacterTypes.Key
type Layout = Fields.Layout
type Npc = CharacterTypes.Npc
type PublicState = Public.State
type Setup = CharacterTypes.Setup
type Sleeper = Types.Sleeper
type StepState = State.State
type Values = State.Values
type Viewer = Relay.Viewer
type World = State.World

local Store = {
	RECENT = RECENT,
	NUMBER_BYTES = NUMBER_BYTES,
	TICK_BYTES = TICK_BYTES,
	WAIT_BYTES = WAIT_BYTES,
	RIG = RIG,

	running = nil :: Setup?, -- The server's setup, once start has run

	-- Every live body by slot: its state, which the relay reads, and its last command's look, whose pitch and head
	-- offset its record and its history carry
	states = {} :: { [number]: StepState },
	stepped = {} :: { [number]: Command },

	-- Each body's public state, refilled at most once a step: its steps so far, and the step it was last filled at
	publics = {} :: { [number]: PublicState },
	versions = {} :: { [number]: number },
	filled = {} :: { [number]: number },

	-- Each character's last RECENT stepped commands by slot: the number, the tick it ran on unwrapped, and its queue
	-- wait, the ring index the next one goes at, and how many the ring holds
	recentNumbers = buffer.create(SLOTS * RECENT * NUMBER_BYTES),
	recentTicks = buffer.create(SLOTS * RECENT * TICK_BYTES),
	recentWaits = buffer.create(SLOTS * RECENT * WAIT_BYTES),
	recentNext = buffer.create(SLOTS),
	recentHeld = buffer.create(SLOTS),

	-- Each character's relay tick its connection last sampled its ping on, unwrapped, an f64 by slot
	sampledAt = buffer.create(SLOTS * TICK_BYTES),

	-- Each character by slot: its connection, its viewer the relay is handed, whether the game made it Invisible, and
	-- whether its player left before the game destroyed it
	links = {} :: { [number]: Connection },
	viewers = {} :: { [number]: Viewer },
	invisible = {} :: { [number]: boolean },
	departed = {} :: { [number]: boolean },
	rejected = {} :: { [number]: boolean }, -- The current life's OwnerState failed to encode, until the next good one

	byKey = {} :: { [Key]: Character }, -- Each player's or bot's character, until it leaves or is destroyed
	owned = {} :: { [Character]: Connection }, -- Each character's connection, until destroy releases it
	outfits = {} :: { [number]: Values }, -- Each slot's look as the game last set it, which a body is given at a death
	characterHandles = {} :: { [number]: Character },
	npcHandles = {} :: { [number]: Npc },
	sleeperHandles = {} :: { [number]: Sleeper },

	-- The live handles in slot order, each list replaced whole on a create or a destroy so a stage walking one keeps it
	characterList = {} :: { Character },
	npcList = {} :: { Npc },
	sleeperList = {} :: { Sleeper },

	relayTick = 0, -- The relay tick the relay stage last ran, unwrapped, so the next block rides the one after
	checks = false, -- Whether a client whose check agrees is sent an acknowledgment in place of its OwnerState

	-- The acknowledgments a relay run queued, in order, and each one's bytes kept at its slot
	ackQueue = {} :: { Character },
	ackCount = 0,
	ackBytes = buffer.create(SLOTS * OWNER_ACK_BYTES),

	-- OwnerStates sent in full and as acknowledgments, the compares made against a real check, and those that missed
	ownerFull = 0,
	ownerAcks = 0,
	ownerChecked = 0,
	ownerMismatches = 0,

	-- The Moves Volt's listener filed since the last decode, each one's values side by side, and commands' clock as
	-- Volt delivered each
	pendingCount = 0,
	pendingKeys = {} :: { [number]: Key },
	pendingCommands = {} :: { [number]: number },
	pendingAcknowledged = {} :: { [number]: number },
	pendingReceived = {} :: { [number]: number },
	pendingDelays = {} :: { [number]: number },
	pendingWires = {} :: { [number]: { Command.Wire } },
	pendingArrivals = {} :: { [number]: number },
}

local States: { [number]: StepState } = Store.states
local Stepped: { [number]: Command } = Store.stepped
local Publics: { [number]: PublicState } = Store.publics
local Versions: { [number]: number } = Store.versions
local Filled: { [number]: number } = Store.filled
local Links: { [number]: Connection } = Store.links
local Viewers: { [number]: Viewer } = Store.viewers
local Invisible: { [number]: boolean } = Store.invisible
local Departed: { [number]: boolean } = Store.departed
local Outfits: { [number]: Values } = Store.outfits
local CharacterHandles: { [number]: Character } = Store.characterHandles
local NpcHandles: { [number]: Npc } = Store.npcHandles
local SleeperHandles: { [number]: Sleeper } = Store.sleeperHandles

-- The handles of one kind, in slot order, from their table by slot
local function listed<T>(bySlot: { [number]: T }): { T }
	local list: { T } = {}

	for slot: number = 0, SLOTS - 1 do
		local handle: T? = bySlot[slot]
		if handle ~= nil then
			table.insert(list, handle)
		end
	end

	return list
end

-- The live players' and NPCs' states in slot order, which the world's hull tests block against
local function bodies(): { StepState }
	local list: { StepState } = {}

	for slot: number = 0, SLOTS - 1 do
		if CharacterHandles[slot] ~= nil or NpcHandles[slot] ~= nil then
			table.insert(list, States[slot])
		end
	end

	return list
end

--[[
    Files a character's handle under its slot, or takes the slot's out with
    nil, and gives the world its live bodies again
--]]

function Store.setCharacter(slot: number, character: Character?, world: World)
	Store.rejected[slot] = nil
	CharacterHandles[slot] = character
	Store.characterList = listed(CharacterHandles)
	World.setBodies(world, bodies())
end

--[[
    Files an NPC's handle under its slot, or takes the slot's out with nil,
    and gives the world its live bodies again
--]]

function Store.setNpc(slot: number, npc: Npc?, world: World)
	NpcHandles[slot] = npc
	Store.npcList = listed(NpcHandles)
	World.setBodies(world, bodies())
end

--[[
    Files a sleeper's handle under its slot, or takes the slot's out with nil
--]]

function Store.setSleeper(slot: number, sleeper: Sleeper?)
	SleeperHandles[slot] = sleeper
	Store.sleeperList = listed(SleeperHandles)
end

--[[
    Readies a slot's body data for a new body, its look along facing, its
    public state empty and no step yet
--]]

function Store.claim(slot: number, state: StepState, facing: number)
	local look: Command = Command.new()
	look.yaw = facing

	States[slot] = state
	Stepped[slot] = look
	Publics[slot] = Public.new()
	Versions[slot] = 0
	Filled[slot] = -1
end

--[[
    Forgets a slot's body data, for a destroy
--]]

function Store.forget(slot: number)
	States[slot] = nil
	Stepped[slot] = nil
	Publics[slot] = nil
	Versions[slot] = nil
	Filled[slot] = nil
	Links[slot] = nil
	Viewers[slot] = nil
	Invisible[slot] = nil
	Departed[slot] = nil
	Outfits[slot] = nil
end

--[[
    A declared field's value when a body is built: its start, or for a field
    that gives none the value that holds nothing, false, the number nearest 0
    its range holds, an empty list, or a group of those
--]]

local function startOf(entry: Entry): any
	if entry.start ~= nil then
		return entry.start
	elseif entry.count > 0 then
		return {}
	elseif entry.type == "bool" then
		return false
	elseif entry.type == "group" then
		local group: Values = {}
		for _, inner: Entry in entry.fields do
			group[inner.name] = startOf(inner)
		end

		return group
	end

	return math.clamp(0, entry.min, entry.max)
end

--[[
    Fills a new body's rule-state and server-set blocks from the game's
    declarations
--]]

function Store.fillBlocks(state: StepState, layout: Layout)
	for _, entry: Entry in layout.rules.entries do
		state.block[entry.name] = startOf(entry)
	end

	for _, entry: Entry in layout.server.entries do
		state.fields[entry.name] = startOf(entry)
	end
end

--[[
    A copy of the game's values into a table of the body's own, nested
    lists and groups copied too
--]]

local function copyInto(from: Values, into: Values)
	table.clear(into)

	for key: string, value: any in from do
		if type(value) == "table" then
			local inner: Values = {}
			copyInto(value, inner)
			into[key] = inner
		else
			into[key] = value
		end
	end
end
Store.copyInto = copyInto

--[[
    Keeps a copy of the look the game set for a slot, so a body made from it
    is given the same
--]]

function Store.keepOutfit(slot: number, outfit: Values)
	local kept: Values = Outfits[slot] or {}
	Outfits[slot] = kept
	copyInto(outfit, kept)
end

return Store
