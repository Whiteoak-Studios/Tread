--[[
    The NPC handle's methods, merged onto the class: the command it steps
    from, waking and idling it, its state, its death and its end
--]]

--!strict
--!native
local Orders = {}

local CharacterTypes = require(script.Parent.Parent.Config.Types.Characters)
local Guards = require(script.Parent.Guards)
local Handles = require(script.Parent.Handles)
local History = require(script.Parent.Parent.History)
local Public = require(script.Parent.Parent.Parent.Step.Public)
local State = require(script.Parent.Parent.Parent.Step.State)
local Steps = require(script.Parent.Steps)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Parent.Types)

type Body = Types.Body
type Command = State.Command
type Npc = CharacterTypes.Npc
type PublicState = Public.State
type Setup = CharacterTypes.Setup

local Stepped: { [number]: Command } = Store.stepped

--- Issues the command the NPC steps from every tick while awake: its move,
--- buttons, look and the game's declared fields, its presses applied once
--- @method command
--- @within Npc
--- @param command Command

function Orders.command(self: Npc, command: Command)
	Guards.live(self, "npc:command")
	self._inner:command(command)

	-- The look its record and history carry, the head offset held to the cone as the step holds it
	local cone: number = Guards.running("npc:command").headCone
	local look: Command = Stepped[self._slot]
	look.yaw = command.yaw
	look.pitch = command.pitch
	look.headYaw = math.clamp(command.headYaw, -cone, cone)
	look.headPitch = math.clamp(command.headPitch, -cone, cone)
end

--- Wakes the NPC or idles it. An idle NPC takes no step and keeps its last
--- history sample
--- @method setAwake
--- @within Npc
--- @param awake boolean

function Orders.setAwake(self: Npc, awake: boolean)
	Guards.live(self, "npc:setAwake")
	self._inner:setAwake(awake)
end

--- The state the last tick produced for the NPC, as a character's
--- @method getState
--- @within Npc
--- @return State

function Orders.getState(self: Npc): PublicState
	Guards.live(self, "npc:getState")

	return Steps.fill(self._slot, Guards.running("npc:getState"))
end

--[[
    Takes an NPC out for good: its slot, its place in the range query, its
    history and its place in every view
--]]

local function retireNpc(npc: Npc, setup: Setup)
	local slot: number = npc._slot
	npc._live = false

	History.clear(slot)
	Store.forget(slot)

	Store.setNpc(slot, nil, setup.world)
	npc._inner:destroy()
end

--- Ends the NPC in a death, as a character's: a body in a slot of its own
--- where it lies, the death sent to each player sent the NPC and the
--- moderators watching them, and the NPC out of everything at once
--- @method die
--- @within Npc
--- @param push Vector3?
--- @return Body

function Orders.die(self: Npc, push: Vector3?): Body
	Guards.live(self, "npc:die")

	local direction: vector = Guards.pushOf(push, "npc:die")
	local setup: Setup = Guards.running("npc:die")
	local body: Body = Handles.bury(self._slot, self._generation, nil, direction, setup)
	retireNpc(self, setup)

	return body
end

--- Ends the NPC, releasing its slot, its place in the range query, its
--- history and its place in every viewer's view, or after a death nothing
--- more, since the death released them
--- @method destroy
--- @within Npc

function Orders.destroy(self: Npc)
	if self._destroyed then
		error("npc:destroy ran on an NPC already destroyed", 2)
	end

	self._destroyed = true

	if self._live then
		retireNpc(self, Guards.running("npc:destroy"))
	end
end

return Orders
