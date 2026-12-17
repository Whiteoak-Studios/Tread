--[[
    What a connection's body steps on each tick: the real command filed for
    it with its presses and those carried from discarded commands, or a
    stand-in holding the last real command's inputs
--]]

--!strict
--!native
local Config = require(script.Parent.Parent.Parent.Config)
local Connections = require(script.Parent.Parent.Connections)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Fields = require(script.Parent.Parent.Parent.Codec.Fields)
local Presses = require(script.Parent.Presses)
local Reports = require(script.Parent.Parent.Reports)
local Ring = require(script.Parent.Ring)
local State = require(script.Parent.Parent.Parent.Step.State)

local WRAP: number = Constants.U16_VALUES -- A command number is a u16

type Command = State.Command
type Connection = Connections.Connection
type Entry = Fields.Entry
type Intake = Ring.Intake
type Layout = Fields.Layout
type Pressed = State.Pressed
type Slot = Ring.Slot
type Values = State.Values

-- From the shared table and the compiled layout at start
local Entries: { Entry } = {} -- The game's command fields
local Carried: { Entry } = {} -- Those a discarded command carries into the next real one
local StandIn: number = 0 -- Ticks a stand-in repeats the held inputs for
local QueueWait: number = 0 -- The most queue wait a command's take reports
local Rate: number = 0 -- Simulation ticks a second
local Size: number = 0 -- Slots in each ring, the ticks from Behind to Ahead

local Running = {}

--[[
    Takes the shared table's stand-in ticks, queue wait and simulation
    rate, the game's command fields from the layout, and the ring's size
    Commands.start worked out. It runs once, from there
--]]

function Running.start(shared: Config.Shared, layout: Layout, size: number)
	StandIn = shared.ticks.standIn
	QueueWait = shared.ticks.queueWait
	Rate = shared.rates.simulation
	Size = size

	Entries = layout.command.entries
	for _, entry: Entry in Entries do
		if entry.kind == "carried" then
			table.insert(Carried, entry)
		end
	end
end

-- The command held for the newest tick before full, whatever became of it, or nil when the ring holds none
local function before(intake: Intake, full: number): Command?
	local slots: { Slot } = intake.slots

	for back: number = full - 1, full - Size + 1, -1 do
		local held: Slot = slots[back % Size + 1]
		if held.full == back then
			return held.command
		end
	end

	return nil
end

--[[
    Sets a command's presses: each button held in it and not in the
    client's command before it, the newest earlier one the ring holds, or
    the last real command run when it holds none
--]]

local function press(intake: Intake, full: number, command: Command)
	local jump: boolean, crouch: boolean, sprint: boolean, aim: boolean
	local previous: Command? = before(intake, full)

	if previous then
		jump, crouch, sprint, aim = previous.jump, previous.crouch, previous.sprint, previous.aim
	else
		local levels: Pressed = intake.levels
		jump, crouch, sprint, aim = levels.jump, levels.crouch, levels.sprint, levels.aim
	end

	local pressed: Pressed = command.pressed
	pressed.jump = command.jump and not jump
	pressed.crouch = command.crouch and not crouch
	pressed.sprint = command.sprint and not sprint
	pressed.aim = command.aim and not aim
end

-- Carries a discarded command's jump and crouch presses, and its carried fields by OR or by addition, into a real one
local function carry(intake: Intake, full: number, late: Command, command: Command)
	press(intake, full, late)

	local pressed: Pressed = command.pressed
	pressed.jump = pressed.jump or late.pressed.jump
	pressed.crouch = pressed.crouch or late.pressed.crouch

	local fields: Values = command.fields
	for _, entry: Entry in Carried do
		local name: string = entry.name

		if entry.type == "bool" then
			fields[name] = fields[name] or late.fields[name]
		else
			fields[name] = math.min(fields[name] + late.fields[name], entry.max)
		end
	end
end

--[[
    Runs the real command filed for a tick: its presses, those of every
    command discarded since the last real one inside the stand-in window,
    and the gap it ends. Gives it as Commands.take does

    @ tookAt | the clock at the tick's first take, which the command waited until
--]]

function Running.takeReal(
	connection: Connection,
	intake: Intake,
	held: Slot,
	full: number,
	tookAt: number
): (Command, boolean, number)
	local command: Command = held.command
	press(intake, full, command)

	local from: number = full - StandIn
	local real: number? = intake.real
	if real ~= nil and real >= from then
		from = real + 1
	end

	for back: number = from, full - 1 do
		local late: Slot = intake.slots[back % Size + 1]
		if late.full == back and late.status == "late" then
			carry(intake, back, late.command, command)
			late.status = "spent"
		end
	end

	held.status = "ran"
	intake.real = full

	local levels: Pressed = intake.levels
	levels.jump = command.jump
	levels.crouch = command.crouch
	levels.sprint = command.sprint
	levels.aim = command.aim

	if intake.standIns > 0 then
		Reports.fire(connection.player, "gap", intake.standIns / Rate)
		intake.standIns = 0
	end

	return command, false, math.min((tookAt - held.arrived) * Rate, QueueWait)
end

--[[
    Readies the stand-in for a run of them: the last real command's held
    inputs and held fields, or none with no real command held, and never a
    press
--]]

local function prepare(intake: Intake)
	local standIn: Command = intake.standIn
	local last: Command? = nil

	local real: number? = intake.real
	if real ~= nil then
		local held: Slot = intake.slots[real % Size + 1]
		if held.full == real then
			last = held.command
		end
	end

	local pressed: Pressed = standIn.pressed
	pressed.jump = false
	pressed.crouch = false
	pressed.sprint = false
	pressed.aim = false
	standIn.jump = false

	if last then
		standIn.forward = last.forward
		standIn.right = last.right
		standIn.crouch = last.crouch
		standIn.sprint = last.sprint
		standIn.aim = last.aim
		standIn.yaw = last.yaw
		standIn.pitch = last.pitch
		standIn.lean = last.lean
		standIn.headYaw = last.headYaw
		standIn.headPitch = last.headPitch
	else
		standIn.forward = 0
		standIn.right = 0
		standIn.crouch = false
		standIn.sprint = false
		standIn.aim = false
		standIn.yaw = 0
		standIn.pitch = 0
		standIn.lean = 0
		standIn.headYaw = 0
		standIn.headPitch = 0
	end

	local fields: Values = standIn.fields
	for _, entry: Entry in Entries do
		local name: string = entry.name

		if last and entry.kind == "held" then
			fields[name] = Presses.copy(last.fields[name], fields[name])
		else
			fields[name] = Presses.neutral(entry, fields[name])
		end
	end
end

--[[
    Steps a stand-in for a tick with no real command: for ticks.standIn
    ticks the last real command's held inputs, and after them no move and
    no sprint, with posture, aim, look, lean and the held fields kept.
    Gives it as Commands.take does
--]]

function Running.takeStandIn(connection: Connection, intake: Intake, full: number): (Command, boolean, number)
	intake.standIns += 1

	local standIn: Command = intake.standIn
	if intake.standIns == 1 then
		prepare(intake)
	end

	if intake.standIns > StandIn then
		standIn.forward = 0
		standIn.right = 0
		standIn.sprint = false
	end

	standIn.number = full % WRAP

	Reports.fire(connection.player, "standIn", intake.standIns)

	return standIn, true, 0
end

return Running
