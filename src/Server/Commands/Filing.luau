--[[
    Files each command of a received Move by the tick it belongs to: the
    copies lazy decode passes over, the decode, and each first copy kept,
    discarded or dropped and each later one compared with it
--]]

--!strict
--!native
local Command = require(script.Parent.Parent.Parent.Codec.Command)
local Config = require(script.Parent.Parent.Parent.Config)
local Connections = require(script.Parent.Parent.Connections)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Fields = require(script.Parent.Parent.Parent.Codec.Fields)
local Move = require(script.Parent.Parent.Parent.Codec.Move)
local Presses = require(script.Parent.Presses)
local Public = require(script.Parent.Parent.Parent.Step.Public)
local Reports = require(script.Parent.Parent.Reports)
local Ring = require(script.Parent.Ring)
local Sequence = require(script.Parent.Parent.Parent.Codec.Sequence)
local State = require(script.Parent.Parent.Parent.Step.State)

local WRAP: number = Constants.U16_VALUES -- A command number is a u16

-- The longest move an honest client puts on the wire, squared: a full input, and half a step of rounding on each axis
local LONGEST_SQUARED: number = (Constants.MOVE_STEPS + math.sqrt(2) / 2) ^ 2

type Command = State.Command
type Connection = Connections.Connection
type Entry = Fields.Entry
type Intake = Ring.Intake
type Layout = Fields.Layout
type Slot = Ring.Slot
type Status = Ring.Status
type Wire = Command.Wire

local Incoming: Move.Incoming = Move.incoming() -- Each Move decodes here first, so a refused one changes nothing
local Skip: { boolean } = table.create(Constants.MAX_COMMANDS, false) -- The positions of a Move the decode passes over

-- From the shared table and the compiled layout at start
local Limits: Command.Limits = { lean = 0, headCone = 0 }
local Dropped: { Entry } = {} -- The game's command fields whose presses a discarded command loses, such as shots
local Ahead: number = 0 -- The furthest ahead of the newest tick stepped a command is filed
local Behind: number = 0 -- Ticks the ring holds at and before the newest stepped
local Size: number = 0 -- Slots in each ring, the ticks from Behind to Ahead

local Filing = {}

--[[
    Takes the shared table's ticks ahead and the step's lean and head cone
    limits, the fields a discarded command drops from the layout, and the
    ring's window Commands.start worked out. It runs once, from there
--]]

function Filing.start(shared: Config.Shared, layout: Layout, behind: number, size: number)
	Ahead = shared.ticks.ahead
	Limits.lean = shared.step.lean
	Limits.headCone = shared.step.headCone
	Behind = behind
	Size = size

	for _, entry: Entry in layout.command.entries do
		if entry.kind == "dropped" then
			table.insert(Dropped, entry)
		end
	end
end

-- Whether a later copy of a command differs from its first copy, in Tread's own fields or the game's bytes
local function differs(held: Slot, wire: Wire): boolean
	if
		held.moveX ~= wire.moveX
		or held.moveZ ~= wire.moveZ
		or held.buttons ~= wire.buttons
		or held.yaw ~= wire.yaw
		or held.pitch ~= wire.pitch
		or held.lean ~= wire.lean
		or held.headYaw ~= wire.headYaw
		or held.headPitch ~= wire.headPitch
	then
		return true
	end

	local bytes: buffer = wire.fields
	local length: number = buffer.len(bytes)
	if length ~= held.length then
		return true
	end

	for offset: number = 0, length - 1 do
		if buffer.readu8(bytes, offset) ~= buffer.readu8(held.fields, offset) then
			return true
		end
	end

	return false
end

--[[
    Files a command's first copy in its tick's slot: the wire as Volt
    delivered it, which every later copy is compared with, its check, and
    the decoded command, swapped with the one the slot held so neither is
    made anew
--]]

local function keep(held: Slot, full: number, status: Status, arrived: number, wire: Wire, position: number)
	held.full = full
	held.status = status
	held.arrived = arrived
	held.moveX = wire.moveX
	held.moveZ = wire.moveZ
	held.buttons = wire.buttons
	held.yaw = wire.yaw
	held.pitch = wire.pitch
	held.lean = wire.lean
	held.headYaw = wire.headYaw
	held.headPitch = wire.headPitch
	held.check = wire.check

	local length: number = buffer.len(wire.fields)
	buffer.copy(held.fields, 0, wire.fields, 0, length)
	held.length = length

	local decoded: Command = Incoming.commands[position]
	Incoming.commands[position] = held.command
	held.command = decoded
end

-- Reports a command that arrived after its tick ran with a stand-in, and the shots in it, which never carry
local function discard(connection: Connection, command: Command, late: number)
	Reports.fire(connection.player, "late", late)

	local shots: number = 0
	for _, entry: Entry in Dropped do
		shots += Presses.presses(entry, command.fields[entry.name])
	end

	if shots > 0 then
		Reports.fire(connection.player, "lateShot", shots)
	end
end

--[[
    Keeps a command numbered past every one filed or reported late as the
    newest, with its look on the ground: its base yaw turned by its head
    offset, held to the head cone, its pitch left out. False for any other
--]]

local function advance(intake: Intake, command: Command): boolean
	local newest: number? = intake.newest
	if newest ~= nil and Sequence.difference(command.number, newest) <= 0 then
		return false
	end

	intake.newest = command.number
	intake.look = Public.look(command.yaw, 0, command.headYaw, 0, Limits.headCone)

	return true
end

--[[
    Marks in Skip each command of a Move the filing loop would find held and
    the same as its first copy: inside the ring's window, its tick in its
    slot, and no difference that differs finds, so the decode numbers it
    and reads nothing else. Gives how many it marks
--]]

local function mark(intake: Intake, now: number, command: number, wires: { Wire }): number
	local slots: { Slot } = intake.slots
	local marked: number = 0

	for position: number = 1, #wires do
		local lead: number = Sequence.difference((command - (position - 1)) % WRAP, now)
		local same: boolean = false

		if lead <= Ahead and lead > -Behind then
			local full: number = now + lead
			local held: Slot = slots[full % Size + 1]
			same = held.full == full and not differs(held, wires[position])
		end

		Skip[position] = same
		if same then
			marked += 1
		end
	end

	return marked
end

--[[
    Decodes a Move into Incoming, the copies the ring holds the same marked
    first while lazy decode is on, so the decode passes over them. Gives the
    index of the first game field that failed, nil when none did, and how
    many copies it marked
--]]

function Filing.decode(
	intake: Intake,
	now: number?,
	lazy: boolean,
	command: number,
	acknowledged: number,
	received: number,
	delay: number,
	wires: { Wire },
	layout: Layout
): (number?, number)
	-- Until a tick has run the ring holds nothing, so there is nothing to pass over
	local marked: number = 0
	if lazy and now ~= nil then
		marked = mark(intake, now, command, wires)
	end

	local skip: { boolean }? = marked > 0 and Skip or nil
	local failed: number? = Move.decode(command, acknowledged, received, delay, wires, layout, Limits, Incoming, skip)

	return failed, marked
end

--[[
    Files each command of the Move decode took in by the tick it belongs
    to, as Commands.receive gives: waiting, dropped or discarded, and a
    later copy compared with the first unless decode marked it the same

    @ at | the clock when Volt delivered the Move
    @ newer | how far its acknowledgment is past the newest heard, below 0 for an older Move
    @ marked | the copies decode marked in Skip, 0 for none
--]]

function Filing.file(
	connection: Connection,
	intake: Intake,
	now: number,
	wires: { Wire },
	at: number,
	newer: number,
	marked: number
)
	local skip: { boolean }? = marked > 0 and Skip or nil
	local furthest: number = 0
	for position: number = 1, Incoming.count do
		local decoded: Command = Incoming.commands[position]
		local number: number = decoded.number
		local lead: number = Sequence.difference(number, now)

		if lead > Ahead then
			furthest = math.max(furthest, lead)
		elseif lead <= -Behind then
			-- Older than the ring holds, so only a number newer than every one filed can be a first copy
			if advance(intake, decoded) then
				discard(connection, decoded, 1 - lead)
			end
		else
			local full: number = now + lead
			local held: Slot = intake.slots[full % Size + 1]
			local wire: Wire = wires[position]

			if held.full == full then
				-- A copy marked before the decode was compared there and found the same. A client that replayed
				-- sends the same command with a newer check, which a Move older than the newest heard can't carry
				if not (skip and skip[position]) and differs(held, wire) then
					Reports.fire(connection.player, "moveTamper", number)
				elseif newer >= 0 then
					held.check = wire.check
				end
			else
				advance(intake, decoded)

				if lead > 0 then
					keep(held, full, "queued", at, wire, position)
				else
					keep(held, full, "late", at, wire, position)
					discard(connection, held.command, 1 - lead)
				end

				if wire.moveX * wire.moveX + wire.moveZ * wire.moveZ > LONGEST_SQUARED then
					Reports.fire(connection.player, "moveTamper", number)
				end
			end
		end
	end

	if furthest > 0 then
		Reports.fire(connection.player, "ahead", furthest)
	end
end

return Filing
