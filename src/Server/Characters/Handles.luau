--[[
    The four handles' classes, a character's, an NPC's, a sleeper's and a
    body's: how a character, a sleeper and a body take their slots, the
    sleeper's and the body's methods, and the slot of a handle handed in
--]]

--!strict
--!native
-- The character's and the NPC's methods are merged onto these by name from the files that define them
local Character: { [string]: unknown } = {}
Character.__index = Character

local Npc: { [string]: unknown } = {}
Npc.__index = Npc

local Sleeper = {}
Sleeper.__index = Sleeper

local Body = {}
Body.__index = Body

local AntiEsp = require(script.Parent.Parent.AntiEsp)
local CharacterTypes = require(script.Parent.Parent.Config.Types.Characters)
local Collide = require(script.Parent.Parent.Parent.Step.Collide)
local Connections = require(script.Parent.Parent.Connections)
local Constants = require(script.Parent.Parent.Parent.Constants)
local FocusParts = require(script.Parent.FocusParts)
local Guards = require(script.Parent.Guards)
local History = require(script.Parent.Parent.History)
local Hulls = require(script.Parent.Parent.Parent.Step.Hulls)
local Range = require(script.Parent.Parent.Range)
local Relay = require(script.Parent.Parent.Relay)
local Reliable = require(script.Parent.Parent.Parent.Codec.Reliable)
local Reports = require(script.Parent.Parent.Reports)
local Sleepers = require(script.Parent.Parent.Sleepers)
local Slots = require(script.Parent.Parent.Slots)
local Spectate = require(script.Parent.Parent.Spectate)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Taps = require(script.Parent.Parent.Taps)
local Types = require(script.Parent.Parent.Parent.Types)

local EPOCHS: number = Constants.EPOCHS
local TICK_BYTES: number = Store.TICK_BYTES

type BodySelf = Types.Body
type Connection = Connections.Connection
type Key = CharacterTypes.Key
type Self = Types.Character
type Setup = CharacterTypes.Setup
type SleeperSelf = Types.Sleeper
type StepState = State.State
type Target = CharacterTypes.Target
type Values = State.Values
type Viewer = Relay.Viewer

local States: { [number]: StepState } = Store.states
local Links: { [number]: Connection } = Store.links
local Viewers: { [number]: Viewer } = Store.viewers
local Invisible: { [number]: boolean } = Store.invisible
local Departed: { [number]: boolean } = Store.departed
local ByKey: { [Key]: Self } = Store.byKey
local Owned: { [Self]: Connection } = Store.owned
local Outfits: { [number]: Values } = Store.outfits
local RecentNext: buffer = Store.recentNext
local RecentHeld: buffer = Store.recentHeld
local SampledAt: buffer = Store.sampledAt

local Handles = {
	character = Character,
	npc = Npc,
	sleeper = Sleeper,
}

--[[
    Makes the character a key's in a slot it holds with the state given:
    its connection, its viewer, its place in the range query, the step and
    the hull tests, and for a player its focus part
--]]

local function enlist(key: Key, player: Player?, slot: number, generation: number, state: StepState, setup: Setup): Self
	local connection: Connection = Connections.add(key)
	local position: vector = state.position
	Range.set(slot, position, key.Name)

	Store.claim(slot, state, state.facing)
	buffer.writeu8(RecentNext, slot, 0)
	buffer.writeu8(RecentHeld, slot, 0)

	-- So its first sample, which takes the ping whole, is handed a time above 0
	buffer.writef64(SampledAt, slot * TICK_BYTES, Store.relayTick)
	Links[slot] = connection
	Viewers[slot] = {
		key = key,
		slot = slot,
		position = position,
		acknowledged = 0,
		received = 0,
		target = nil,
		look = nil,
		zoomed = false,
		delay = 0,
	}
	Invisible[slot] = false
	Departed[slot] = nil

	local fields: Types.CharacterFields = {
		player = key,
		_slot = slot,
		_generation = generation,
		_live = true,
		_kept = true,
		_destroyed = false,
	}
	local character: Self = setmetatable(fields, Character) :: any

	ByKey[key] = character
	Owned[character] = connection
	Store.setCharacter(slot, character, setup.world)
	AntiEsp.enlist(Viewers[slot])

	if player then
		FocusParts.give(player, position, setup)
	end

	return character
end
Handles.enlist = enlist

--[[
    A sleeper's handle for a slot that lies as one, in the sleepers' list
--]]

function Handles.rest(slot: number, generation: number): SleeperSelf
	local fields: Types.SleeperFields = { _slot = slot, _generation = generation, _live = true }
	local sleeper: SleeperSelf = setmetatable(fields, Sleeper) :: any

	Store.setSleeper(slot, sleeper)

	return sleeper
end

--[[
    The keys a death goes to: every viewer sent the dying slot, its own
    player when it has one still here, and the moderators watching any of
    them, each once, in a list of its own
--]]

local function witnesses(slot: number, owner: Key?): { Key }
	local keys: { Key } = Relay.viewersOf(slot)
	if owner ~= nil then
		table.insert(keys, owner)
	end

	for index: number = 1, #keys do
		local watchers: { Key }? = Spectate.watchers(keys[index])
		if watchers then
			for _, watcher: Key in watchers do
				if not table.find(keys, watcher) then
					table.insert(keys, watcher)
				end
			end
		end
	end

	return keys
end

--[[
    Lays a body in a slot of its own where a dying slot's body lies, gives
    it the look the game last set, and sends the death, with the body's
    slot and generation and the push, to everyone who sees the dying slot.
    The body's slot table entry goes out before the death
--]]

function Handles.bury(slot: number, generation: number, owner: Key?, push: vector, setup: Setup): BodySelf
	local state: StepState = States[slot]
	local bodySlot: number?, bodyGeneration: number?, lying: StepState? =
		Sleepers.create("Body", state.position, state.facing)
	if bodySlot == nil or bodyGeneration == nil or lying == nil then
		error("No slot was free for a body", 3)
	end

	Store.claim(bodySlot, lying, state.facing)

	local outfit: Values? = Outfits[slot]
	if outfit then
		Relay.setLook(bodySlot, outfit)
		Store.keepOutfit(bodySlot, outfit)
	end

	local dying: number, body: number, x: number, y: number, z: number =
		Reliable.writeDeath(slot, generation, bodySlot, bodyGeneration, push)
	setup.sendDeath(witnesses(slot, owner), dying, body, x, y, z)

	if Taps.reliable then
		Taps.death(slot, dying, body, push)
	end

	local fields: Types.BodyFields = { _slot = bodySlot, _generation = bodyGeneration, _live = true }

	return setmetatable(fields, Body) :: any
end

--[[
    The slot of a handle a game hands in, erroring from the caller of the
    member named on anything else
--]]

function Handles.slotOf(target: Target, member: string): number
	local metatable: any = getmetatable(target :: any)
	if type(target) ~= "table" or (metatable ~= Character and metatable ~= Npc and metatable ~= Sleeper) then
		error(`{member} takes a character, an NPC or a sleeper, not a {typeof(target)}`, 3)
	end

	return target._slot
end

--- Wakes the sleeper as a player's or a bot's character in the same slot,
--- with its generation kept, so viewers see the same body stand up where
--- its fall has it now, through the ceiling check. The history holds its
--- lying shapes up to now, and the epoch moves on. The key must have no
--- character, and a bot a server whose settings give bots.rtt
--- @method wake
--- @within Sleeper
--- @param player Player | Bot
--- @return Character

function Sleeper.wake(self: SleeperSelf, key: Key): Self
	Guards.live(self, "sleeper:wake")

	local setup: Setup = Guards.running("sleeper:wake")
	local player: Player? = Guards.ownerOf(key, "sleeper:wake", setup)
	local slot: number = self._slot
	local _, entry: Slots.Entry? = Slots.get(slot)
	if entry == nil then
		error(`sleeper:wake found no slot table entry for slot {slot}`, 2)
	end

	local state: StepState = States[slot]
	local lying: History.Lying = Sleepers.wake(slot, Store.relayTick)

	self._live = false
	Store.setSleeper(slot, nil)

	Slots.setEntry(slot, { kind = "Player", rig = entry.rig, player = player })
	Store.fillBlocks(state, setup.layout)
	History.seed(slot, Store.relayTick, lying)
	state.posture = "Crouch"
	state.epoch = (state.epoch + 1) % EPOCHS

	local character: Self = enlist(key, player, slot, self._generation, state, setup)

	-- The step's own depenetration runs at its next Walk step, so a game collision function that throws only warns
	Hulls.refresh(setup.world)
	local cleared: boolean, stuck: any = pcall(Collide.depenetrate, state, setup.world, true)
	Hulls.moved(setup.world, state)

	if not cleared then
		warn(`The woken character in slot {slot} wasn't depenetrated, since the collision threw: {stuck}`)
	elseif stuck then
		Reports.fire(key, "stuck", stuck)
	end

	return character
end

--- Moves the sleeper to lie at the CFrame's position along its look,
--- keeping its slot and generation. Its hit shapes take the fall from the
--- next relay tick, each viewer sent it gets a fresh reveal it draws as a
--- fall, and its anti-ESP pairs are tested again at once
--- @method moveTo
--- @within Sleeper
--- @param at CFrame

function Sleeper.moveTo(self: SleeperSelf, at: CFrame)
	Guards.live(self, "sleeper:moveTo")

	local position: vector, facing: number = Guards.placeOf(at, "sleeper:moveTo", "where to move the sleeper")
	local slot: number = self._slot

	Sleepers.move(slot, position, facing, Store.relayTick + 1)
	Relay.reveal(slot)
	AntiEsp.moved(slot)
end

--- Removes the sleeper, as at a kill, releasing its slot, so every viewer
--- sent it gets a hide
--- @method destroy
--- @within Sleeper

function Sleeper.destroy(self: SleeperSelf)
	Guards.live(self, "sleeper:destroy")
	self._live = false

	local slot: number = self._slot
	Store.setSleeper(slot, nil)

	Store.forget(slot)
	Sleepers.remove(slot)
end

--- Removes the body, releasing its slot, so every viewer sent it gets a
--- hide
--- @method destroy
--- @within Body

function Body.destroy(self: BodySelf)
	Guards.live(self, "body:destroy")
	self._live = false

	Store.forget(self._slot)
	Sleepers.remove(self._slot)
end

local _: Types.SleeperOwn, _: Types.BodyOwn = Sleeper, Body

return Handles
