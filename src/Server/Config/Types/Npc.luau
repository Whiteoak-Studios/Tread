--[[
    The inner NPC's instance type: its fields and the methods Orders
    defines, beside the order the server issues it and its landing callback
--]]

--!strict
--!native
local State = require(script.Parent.Parent.Parent.Parent.Step.State)

type Command = State.Command
type State = State.State
type Values = State.Values

-- A command as the server issues it to an NPC: a step command's inputs, whose presses the NPC derives itself
export type Order = {
	forward: number, -- The move axes, each -1 to 1
	right: number,
	jump: boolean, -- The button levels
	crouch: boolean,
	sprint: boolean,
	aim: boolean,
	yaw: number, -- The base look, radians
	pitch: number,
	lean: number, -- Degrees
	headYaw: number, -- The head offset, degrees
	headPitch: number,
	fields: Values, -- The game's declared command fields
}

-- What the server handle is told of each landing that counted, with the speed the NPC met the ground at
export type Landed = (npc: Npc, speed: number) -> ()

export type Fields = {
	slot: number, -- Its slot and that slot's generation, for the whole of its life
	generation: number,
	_state: State,
	_command: Command, -- What it steps from, its presses kept until a step applies them
	_awake: boolean,
	_live: boolean, -- Until destroy
	_waited: boolean, -- Its last turn in a budgeted walk was a wait, so its next turn in one steps whatever the time
	_owesExact: boolean, -- That wait fell on a tick of the step's every-tenth exact check, which its next step runs
}

export type Orders = {
	command: (self: Npc, command: Order) -> (),
	setAwake: (self: Npc, awake: boolean) -> (),
	isAwake: (self: Npc) -> boolean,
	getState: (self: Npc) -> State,
	destroy: (self: Npc) -> (),
}

export type Npc = Fields & Orders

return {}
