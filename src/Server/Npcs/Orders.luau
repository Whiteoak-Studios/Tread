--[[
    The inner NPC's methods, merged onto the class: the command it steps
    from, waking and idling it, its state, and its end
--]]

--!strict
--!native
local Range = require(script.Parent.Parent.Range)
local Slots = require(script.Parent.Parent.Slots)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.Npc)

type Command = State.Command
type Npc = Types.Npc
type Order = Types.Order
type Pressed = State.Pressed
type State = State.State

local Bodies: { Npc } = Store.bodies

local Orders = {}

--[[
    The member named's refusal of an NPC already destroyed, built only then,
    or nil. The member raises it at level 2 itself, which names the line
    that called it
--]]

local function liveRefusal(npc: Npc, member: string): string?
	if not npc._live then
		return `{member} ran on an NPC already destroyed`
	end

	return nil
end

-- npc:command's refusal naming the first part of a command it cannot hold, built only then, or nil
local function commandRefusal(command: Order): string?
	if type(command) ~= "table" then
		return `npc:command takes a command table, not a {typeof(command)}`
	elseif type(command.forward) ~= "number" or type(command.right) ~= "number" then
		return "npc:command takes the move axes as numbers"
	elseif type(command.yaw) ~= "number" or type(command.pitch) ~= "number" or type(command.lean) ~= "number" then
		return "npc:command takes the yaw, pitch and lean as numbers"
	elseif type(command.headYaw) ~= "number" or type(command.headPitch) ~= "number" then
		return "npc:command takes the head offset's yaw and pitch as numbers"
	elseif type(command.jump) ~= "boolean" or type(command.crouch) ~= "boolean" then
		return "npc:command takes the jump and crouch levels as booleans"
	elseif type(command.sprint) ~= "boolean" or type(command.aim) ~= "boolean" then
		return "npc:command takes the sprint and aim levels as booleans"
	elseif type(command.fields) ~= "table" then
		return `npc:command takes the game's declared fields as a table, not a {typeof(command.fields)}`
	end

	return nil
end

--[[
    Issues the command the NPC steps from every tick while awake. Its levels
    repeat each tick, and a level held here and not in the command before
    is a press, kept until a step applies it once. The game's declared
    fields are held as given
--]]

function Orders.command(self: Npc, command: Order)
	local refusal: string? = liveRefusal(self, "npc:command") or commandRefusal(command)
	if refusal then
		error(refusal, 2)
	end

	local own: Command = self._command
	local pressed: Pressed = own.pressed
	pressed.jump = pressed.jump or (command.jump and not own.jump)
	pressed.crouch = pressed.crouch or (command.crouch and not own.crouch)
	pressed.sprint = pressed.sprint or (command.sprint and not own.sprint)
	pressed.aim = pressed.aim or (command.aim and not own.aim)

	own.forward = command.forward
	own.right = command.right
	own.jump = command.jump
	own.crouch = command.crouch
	own.sprint = command.sprint
	own.aim = command.aim
	own.yaw = command.yaw
	own.pitch = command.pitch
	own.lean = command.lean
	own.headYaw = command.headYaw
	own.headPitch = command.headPitch

	-- Whiteoak TODO: a carried or dropped field repeats every tick as a held one does; clearing it after the step
	-- that applies it needs the command declarations from the server's start, once a game sends a press there
	own.fields = command.fields
end

--[[
    Wakes the NPC or idles it. An idle NPC takes no step and keeps its
    state, and its presses wait for the step that wakes it
--]]

function Orders.setAwake(self: Npc, awake: boolean)
	local refusal: string? = liveRefusal(self, "npc:setAwake")
	if refusal then
		error(refusal, 2)
	elseif type(awake) ~= "boolean" then
		error(`npc:setAwake takes a boolean, not a {typeof(awake)}`, 2)
	end

	self._awake = awake
end

--[[
    Whether the NPC steps each tick, for the stages that keep a stepped
    body's history and count the awake NPCs
--]]

function Orders.isAwake(self: Npc): boolean
	return self._awake
end

--[[
    The step's own state for the NPC, the same table from tick to tick,
    which each step moves in place
--]]

function Orders.getState(self: Npc): State
	return self._state
end

--[[
    Ends the NPC: it steps no more, leaves the range query, and its slot
    goes back to the slot table
--]]

function Orders.destroy(self: Npc)
	local refusal: string? = liveRefusal(self, "npc:destroy")
	if refusal then
		error(refusal, 2)
	end

	self._live = false

	local index: number? = table.find(Bodies, self)
	if index then
		table.remove(Bodies, index)
	end

	Range.remove(self.slot)
	Slots.release(self.slot)
end

return Orders
