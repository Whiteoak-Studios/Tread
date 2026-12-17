--[[
    The character's ends, merged onto the class: a sleep that hands its slot
    to a sleeper, a death that lays a body in a slot of its own, and the
    destroy that releases what it still holds
--]]

--!strict
--!native
local Ends = {}

local CharacterTypes = require(script.Parent.Parent.Config.Types.Characters)
local Commands = require(script.Parent.Parent.Commands)
local Connections = require(script.Parent.Parent.Connections)
local Guards = require(script.Parent.Guards)
local Handles = require(script.Parent.Handles)
local History = require(script.Parent.Parent.History)
local Range = require(script.Parent.Parent.Range)
local Relay = require(script.Parent.Parent.Relay)
local Reports = require(script.Parent.Parent.Reports)
local Sleepers = require(script.Parent.Parent.Sleepers)
local Slots = require(script.Parent.Parent.Slots)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Teleport = require(script.Parent.Parent.Teleport)
local Types = require(script.Parent.Parent.Parent.Types)
local Views = require(script.Parent.Views)

type Body = Types.Body
type Character = Types.Character
type Command = State.Command
type Connection = Connections.Connection
type Key = CharacterTypes.Key
type Setup = CharacterTypes.Setup
type Sleeper = Types.Sleeper
type StepState = State.State
type Viewer = Relay.Viewer

local States: { [number]: StepState } = Store.states
local Stepped: { [number]: Command } = Store.stepped
local Links: { [number]: Connection } = Store.links
local Viewers: { [number]: Viewer } = Store.viewers
local Invisible: { [number]: boolean } = Store.invisible
local Departed: { [number]: boolean } = Store.departed
local ByKey: { [Key]: Character } = Store.byKey
local Owned: { [Character]: Connection } = Store.owned

--[[
    Takes a character out of the tick for a death, a sleep or a destroy,
    leaving its slot as it is: its teleport and every spectate of it end,
    and it leaves the step, the hull tests, the range query and the history
--]]

local function retire(character: Character, setup: Setup)
	local slot: number = character._slot
	character._live = false

	Teleport.cancel(slot)
	Views.endSpectates(character.player)

	Store.setCharacter(slot, nil, setup.world)
	Range.remove(slot)
	History.clear(slot)
end

--- Turns the character into a sleeper in its slot, lying where it stands,
--- with its slot, its generation and its look kept, so each viewer lays
--- the same rig down. It leaves the step and every spectate of it ends,
--- and Invisible is cleared. Past the sleepers' share nothing changes, it
--- gives nil and reports sleep with the sleepers held. The game destroys
--- the character after
--- @method sleep
--- @within Character
--- @return Sleeper?

function Ends.sleep(self: Character): Sleeper?
	Guards.live(self, "character:sleep")

	local setup: Setup = Guards.running("character:sleep")
	local slot: number = self._slot
	if not Sleepers.adopt(slot, States[slot]) then
		Reports.fire(self.player, "sleep", Slots.count("Sleeper"))

		return nil
	end

	retire(self, setup)
	self._kept = false

	-- The slot is the sleeper's now, lying level with nothing of the character's own left on it
	Relay.setInvisible(slot, false)
	Links[slot] = nil
	Viewers[slot] = nil
	Invisible[slot] = nil
	Departed[slot] = nil

	local look: Command = Stepped[slot]
	look.pitch = 0
	look.headYaw = 0
	look.headPitch = 0

	return Handles.rest(slot, self._generation)
end

--- Ends the character in a death: a body takes a slot of its own where it
--- lies, wearing its look, and the death, with the body's slot and
--- generation and the attack's direction for the ragdoll's push, nil for
--- none, goes to each player sent the character, its own player and the
--- moderators watching them. The character leaves the step, the relay,
--- the range query and the history at once, and the game destroys it after
--- @method die
--- @within Character
--- @param push Vector3?
--- @return Body

function Ends.die(self: Character, push: Vector3?): Body
	Guards.live(self, "character:die")

	local direction: vector = Guards.pushOf(push, "character:die")
	local setup: Setup = Guards.running("character:die")
	local slot: number = self._slot

	local owner: Key? = nil
	if not Departed[slot] then
		owner = self.player
	end

	local body: Body = Handles.bury(slot, self._generation, owner, direction, setup)
	retire(self, setup)
	States[slot] = nil

	return body
end

--- Ends the character on its death, respawn or leave, releasing all it
--- still holds: its intake and connection record, and unless it slept its
--- slot, and before a death or a sleep its place in the step, the range
--- query, the history and every viewer's view. Its player's relay view
--- stays for the player's next character until the player leaves
--- @method destroy
--- @within Character

function Ends.destroy(self: Character)
	if self._destroyed then
		error("character:destroy ran on a character already destroyed", 2)
	end

	local setup: Setup = Guards.running("character:destroy")
	local slot: number = self._slot
	local key: Key = self.player
	self._destroyed = true

	if self._live then
		retire(self, setup)
	end

	-- A player who left and came back may already own a newer character, whose record stays
	local connection: Connection? = Owned[self]
	Owned[self] = nil

	if ByKey[key] == self then
		ByKey[key] = nil
	end

	if connection then
		if Connections.get(key) == connection then
			Connections.remove(key)
		end

		Commands.remove(connection)
	end

	if self._kept then
		self._kept = false
		Store.forget(slot)
		Slots.release(slot)
	end
end

return Ends
