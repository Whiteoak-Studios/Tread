--[[
    The ring each connection's commands are filed in by tick: what one tick's
    slot and one connection's intake hold, and each connection's intake,
    made the first time Commands hears of it
--]]

--!strict
--!native
local Command = require(script.Parent.Parent.Parent.Codec.Command)
local Connections = require(script.Parent.Parent.Connections)
local Constants = require(script.Parent.Parent.Parent.Constants)
local State = require(script.Parent.Parent.Parent.Step.State)

local NO_TICK: number = -math.huge -- What an unused slot holds, which no tick equals

type Command = State.Command
type Connection = Connections.Connection
type Pressed = State.Pressed

-- What became of a command the ring holds: waiting for its tick, run on it, discarded with its presses still to
-- carry, discarded and done with, or dropped from the queue before its tick
export type Status = "queued" | "ran" | "late" | "spent" | "dropped"

-- One tick's place in a connection's ring: the command that belongs to it, and its first copy as Volt delivered it
export type Slot = {
	full: number, -- The tick, counted on past the u16 wrap
	status: Status,
	arrived: number, -- The clock when Volt delivered its first copy
	command: Command, -- That first copy, decoded
	moveX: number, -- Its wire fields, which every later copy is compared with
	moveZ: number,
	buttons: number,
	yaw: number,
	pitch: number,
	lean: number,
	headYaw: number,
	headPitch: number,
	fields: buffer, -- Its game fields' bytes
	length: number, -- How many of them it filled
	check: number, -- The newest check a copy carried from a Move not older than the newest heard, 0 for none
}

-- Everything Commands keeps for one connection
export type Intake = {
	slots: { Slot }, -- A tick's is at its count modulo the ring's size, plus 1
	acknowledged: number, -- The newest relay sequence the client received, 0 for none
	received: number, -- The 16 sequences before it, bit 0 for the one just before
	delay: number, -- The interpolation delay in milliseconds its newest Move gave
	newest: number?, -- The newest command number filed or reported late
	look: vector?, -- That command's look on the ground, a unit vector
	taken: number?, -- The newest tick a command was taken for
	real: number?, -- The tick of the newest real command it ran
	levels: Pressed, -- That command's button levels, which a press reads when the ring holds no earlier command
	standIns: number, -- Stand-ins in a row since that command
	standIn: Command, -- The stand-in it steps, made once and reused
}

local Intakes: { [Connection]: Intake } = {}

local Ring = {
	Intakes = Intakes, -- Each connection's intake by its connection record, which Commands.remove forgets
}

-- One slot of a ring, holding no tick yet
local function slot(): Slot
	return {
		full = NO_TICK,
		status = "spent",
		arrived = 0,
		command = Command.new(),
		moveX = 0,
		moveZ = 0,
		buttons = 0,
		yaw = 0,
		pitch = 0,
		lean = 0,
		headYaw = 0,
		headPitch = 0,
		fields = buffer.create(Constants.MAX_COMMAND_FIELDS),
		length = 0,
		check = 0,
	}
end

--[[
    A connection's intake, made with a ring of size slots the first time
    Commands hears of it. Anything but a connection record is refused at
    the caller of the Commands member that asked
--]]

function Ring.intakeOf(connection: Connection, size: number): Intake
	local intake: Intake? = Intakes[connection]
	if intake then
		return intake
	elseif type(connection) ~= "table" or connection.player == nil then
		error(`Commands takes a connection record from Connections.add, not a {typeof(connection)}`, 3)
	end

	local slots: { Slot } = {}
	for _ = 1, size do
		table.insert(slots, slot())
	end

	local made: Intake = {
		slots = slots,
		acknowledged = 0,
		received = 0,
		delay = 0,
		newest = nil,
		look = nil,
		taken = nil,
		real = nil,
		levels = { jump = false, crouch = false, sprint = false, aim = false },
		standIns = 0,
		standIn = Command.new(),
	}

	Intakes[connection] = made

	return made
end

return Ring
