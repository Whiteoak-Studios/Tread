--[[
    The character's state as a game reads it and the setters it changes it
    with, merged onto the class: its mode, teleport, posture, fields, look,
    held item, team, visibility and zoom
--]]

--!strict
--!native
local Setters = {}

local AntiEsp = require(script.Parent.Parent.AntiEsp)
local CharacterTypes = require(script.Parent.Parent.Config.Types.Characters)
local Collide = require(script.Parent.Parent.Parent.Step.Collide)
local Commands = require(script.Parent.Parent.Commands)
local Connections = require(script.Parent.Parent.Connections)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Fields = require(script.Parent.Parent.Parent.Codec.Fields)
local Guards = require(script.Parent.Guards)
local Hulls = require(script.Parent.Parent.Parent.Step.Hulls)
local Public = require(script.Parent.Parent.Parent.Step.Public)
local Range = require(script.Parent.Parent.Range)
local Relay = require(script.Parent.Parent.Relay)
local Reports = require(script.Parent.Parent.Reports)
local State = require(script.Parent.Parent.Parent.Step.State)
local Steps = require(script.Parent.Steps)
local Store = require(script.Parent.Store)
local Teleport = require(script.Parent.Parent.Teleport)
local Types = require(script.Parent.Parent.Parent.Types)

local MOVE_MODES: { [string]: boolean } = { Walk = true, Noclip = true, Parked = true } -- What setMode takes

type Character = Types.Character
type Connection = Connections.Connection
type Entry = Fields.Entry
type MoveMode = State.MoveMode
type PublicState = Public.State
type Setup = CharacterTypes.Setup
type StepState = State.State
type Values = State.Values
type Viewer = Relay.Viewer

local States: { [number]: StepState } = Store.states
local Links: { [number]: Connection } = Store.links
local Viewers: { [number]: Viewer } = Store.viewers
local Invisible: { [number]: boolean } = Store.invisible
local Versions: { [number]: number } = Store.versions

local HeldScratch: buffer = buffer.create(Constants.MAX_HELD) -- A held item is packed here to check it

--- The state the last tick produced for the character, on Vector3: its
--- place, motion, mode and posture, its cleared eye and look, its hull
--- center and its standing and lying boxes. The same table, which the next
--- tick, teleport landing, setMode or setDowned refills
--- @method getState
--- @within Character
--- @return State

function Setters.getState(self: Character): PublicState
	Guards.live(self, "character:getState")

	return Steps.fill(self._slot, Guards.running("character:getState"))
end

--- How many of the player's commands wait for ticks after the newest one
--- stepped, from 0 to ticks.ahead, and 0 for a Volt bot, which sends no
--- commands of its own. The client picks how far ahead it runs inside
--- ticks.ahead, so a game that grants anything by the count caps it
--- @method getQueued
--- @within Character
--- @return number

function Setters.getQueued(self: Character): number
	Guards.live(self, "character:getQueued")

	return Commands.depth(Links[self._slot])
end

--- Sets the character's move mode, after the game's own authority check:
--- Walk, Noclip, which flies through everything, or Parked, which holds it
--- still and sends it to no other player. Coming back to Walk runs the exact
--- depenetration, and a body no spot frees is reported as stuck
--- @method setMode
--- @within Character
--- @param mode MoveMode

function Setters.setMode(self: Character, mode: MoveMode)
	Guards.live(self, "character:setMode")
	if not MOVE_MODES[mode] then
		error(`character:setMode takes Walk, Noclip or Parked, not {mode}`, 2)
	end

	local setup: Setup = Guards.running("character:setMode")
	local slot: number = self._slot
	local state: StepState = States[slot]
	local previous: MoveMode = state.moveMode
	state.moveMode = mode
	if previous ~= mode then
		state.strideTicks = 0
	end

	Versions[slot] += 1 -- So the next getState refills with the new mode

	if previous ~= "Walk" and mode == "Walk" then
		Hulls.refresh(setup.world)
		local stuck: number? = Collide.depenetrate(state, setup.world, true)
		Hulls.moved(setup.world, state)
		Range.set(slot, state.position, self.player.Name)

		if stuck then
			Reports.fire(self.player, "stuck", stuck)
		end
	end

	Relay.setInvisible(slot, Invisible[slot] or mode == "Parked")
end

--- The one teleport function: moves the character's feet to the CFrame's
--- position, facing along its look, once the destination is ready or the
--- teleport timeout passes, with its velocity zeroed, its epoch moved on
--- and its queued commands dropped, then raises onTeleported. It returns at
--- once, a second teleport replaces the first, and a death, a sleep or a
--- destroy cancels it
--- @method teleport
--- @within Character
--- @param at CFrame

function Setters.teleport(self: Character, at: CFrame)
	Guards.live(self, "character:teleport")
	Guards.placeOf(at, "character:teleport", "where to move the character")

	Teleport.schedule(self, at, States[self._slot], Links[self._slot])
end

--- Puts the character in the Downed posture or takes it out. Out of it,
--- the character crouches, and the step stands it up through its usual
--- ceiling check
--- @method setDowned
--- @within Character
--- @param downed boolean

function Setters.setDowned(self: Character, downed: boolean)
	Guards.live(self, "character:setDowned")
	if type(downed) ~= "boolean" then
		error(`character:setDowned takes true or false, not {downed}`, 2)
	end

	local slot: number = self._slot
	local state: StepState = States[slot]
	if downed then
		state.strideTicks = 0
		state.posture = "Downed"
	elseif state.posture == "Downed" then
		state.posture = "Crouch"
	end

	Versions[slot] += 1 -- So the next getState refills with the new posture
end

--- Sets one of the game's declared server-set fields, such as being
--- revived, which the rules function reads and the owner's prediction
--- gets through OwnerState. A name the game declares no such field for, a
--- list or a group, or a value outside its declaration is refused
--- @method setField
--- @within Character
--- @param name string
--- @param value number | boolean

function Setters.setField(self: Character, name: string, value: number | boolean)
	Guards.live(self, "character:setField")

	local entry: Entry? = Guards.running("character:setField").serverFields[name]
	if not entry then
		error(`character:setField takes a server-set field the game declares, and {name} is none`, 2)
	elseif entry.count > 0 or entry.type == "group" then
		error(`character:setField takes a number or a boolean, and {name} is a list or a group`, 2)
	elseif entry.type == "bool" then
		if type(value) ~= "boolean" then
			error(`character:setField takes true or false for {name}, not {value}`, 2)
		end
	elseif not (type(value) == "number" and value % 1 == 0 and value >= entry.min and value <= entry.max) then
		error(`character:setField takes a whole number from {entry.min} to {entry.max} for {name}, not {value}`, 2)
	end

	States[self._slot].fields[name] = value
end

--- Sets the character's look, the game's declared slot-table fields, which
--- each player sent the character gets with its reveal and again on each
--- change. A value outside its declaration is refused
--- @method setOutfit
--- @within Character
--- @param outfit Outfit

function Setters.setOutfit(self: Character, outfit: Values)
	Guards.live(self, "character:setOutfit")
	Guards.expect(outfit, "table", "character:setOutfit", "the look's fields")

	Relay.setLook(self._slot, outfit)
	Store.keepOutfit(self._slot, outfit)
end

--- Sets the character's held item, the game's declared held-item fields,
--- sent the way the look is, or empties its hands with nil. A value outside
--- its declaration is refused
--- @method setHeld
--- @within Character
--- @param held Held?

function Setters.setHeld(self: Character, held: Values?)
	Guards.live(self, "character:setHeld")

	local into: Values = States[self._slot].held
	if held == nil then
		table.clear(into)

		return
	end

	Guards.expect(held, "table", "character:setHeld", "the held item's fields")

	-- Packed once to check it, so a value its declaration doesn't hold is refused here and never on the relay tick
	Fields.write(Guards.running("character:setHeld").held, held, HeldScratch, 0)
	Store.copyInto(held, into)
end

--- Gives the character a team, nil for none. Two characters carrying the
--- same team are always sent each other, and anti-ESP hides neither from
--- the other. A new character starts with none
--- @method setTeam
--- @within Character
--- @param team number?

function Setters.setTeam(self: Character, team: number?)
	Guards.live(self, "character:setTeam")

	-- NaN is the one number that differs from itself
	if team ~= nil and (type(team) ~= "number" or team ~= team) then
		error(`character:setTeam takes a team as a number or nil, not {team}`, 2)
	end

	AntiEsp.setTeam(self._slot, team)
end

--- Sends the character to no other player while on, teammates included,
--- or sends it again
--- @method setInvisible
--- @within Character
--- @param invisible boolean

function Setters.setInvisible(self: Character, invisible: boolean)
	Guards.live(self, "character:setInvisible")
	if type(invisible) ~= "boolean" then
		error(`character:setInvisible takes true or false, not {invisible}`, 2)
	end

	local slot: number = self._slot
	Invisible[slot] = invisible
	Relay.setInvisible(slot, invisible or States[slot].moveMode == "Parked")
end

--- Sends the character's player every other player at the nearest distance
--- band's rates while on, wherever those players stand, as for a player
--- zoomed in with a scope, or at each one's own band's rates again. Its
--- relevancy, anti-ESP, the weights, NPCs' rates and the out-of-view rule stay
--- as they are, and a moderator spectating it is sent what it is. A new
--- character starts with it off
--- @method setZoomed
--- @within Character
--- @param zoomed boolean

function Setters.setZoomed(self: Character, zoomed: boolean)
	Guards.live(self, "character:setZoomed")
	if type(zoomed) ~= "boolean" then
		error(`character:setZoomed takes true or false, not {zoomed}`, 2)
	end

	Viewers[self._slot].zoomed = zoomed
end

return Setters
