--[[
    The server's intake of each connection's Moves: each command filed by the
    tick it belongs to, the command or stand-in each tick runs with its
    presses, the newest look, and the relay's acknowledgments sent back
--]]

--!strict
--!native
local Command = require(script.Parent.Parent.Codec.Command)
local Config = require(script.Parent.Parent.Config)
local Connections = require(script.Parent.Connections)
local Constants = require(script.Parent.Parent.Constants)
local Fields = require(script.Parent.Parent.Codec.Fields)
local Filing = require(script.Filing)
local Reports = require(script.Parent.Reports)
local Ring = require(script.Ring)
local Running = require(script.Running)
local Sequence = require(script.Parent.Parent.Codec.Sequence)
local State = require(script.Parent.Parent.Step.State)

type Command = State.Command
type Connection = Connections.Connection
type Intake = Ring.Intake
type Layout = Fields.Layout
type Slot = Ring.Slot
type Wire = Command.Wire

local Intakes: { [Connection]: Intake } = Ring.Intakes
local Now: number? = nil -- The newest tick stepped, counted on past the u16 wrap, nil before the first

local Lazy: boolean = true -- Whether a copy the same as the one the ring holds for its tick goes unread
local Skipped: number = 0 -- The commands passed over unread since start

local Clock: () -> number = os.clock -- Seconds, which a command's arrival and the tick that takes it are timed on
local TookAt: number = 0 -- The clock at the newest tick's first take, which each command that tick takes waited until

-- From the shared table and the compiled layout at start
local Compiled: Layout? = nil
local Ahead: number = 0 -- The furthest ahead of the newest tick stepped a command is filed
local Behind: number = 0 -- Ticks the ring holds at and before the newest stepped
local Size: number = 0 -- Slots in each ring, the ticks from Behind to Ahead

local Commands = {}

--[[
    Takes the shared table's ticks, its simulation rate and the step's lean
    and head cone limits, and the layout Fields.compile made of its
    declarations. It runs once, before the first Move
--]]

function Commands.start(shared: Config.Shared, layout: Layout)
	if Compiled then
		error("Commands.start runs once, and it has already run", 2)
	end

	Ahead = shared.ticks.ahead

	-- A Move's worth of ticks, so a later Move's copy still finds its first, and the stand-in window with the tick it
	-- ends on, so a discarded command is still held when the real command its presses carry into runs
	Behind = math.max(Constants.MAX_COMMANDS, shared.ticks.standIn + 1)
	Size = Ahead + Behind

	Filing.start(shared, layout, Behind, Size)
	Running.start(shared, layout, Size)

	Compiled = layout
end

--[[
    Hands Commands the clock in seconds it times each command's queue
    wait on, in place of os.clock, so a case can set the time by hand
--]]

function Commands.setClock(clock: () -> number)
	if type(clock) ~= "function" then
		error(`Commands.setClock takes a function giving seconds, not a {typeof(clock)}`, 2)
	end

	Clock = clock
end

--[[
    The time on the clock Commands times queue waits on, which the server
    stamps each Move with as Volt delivers it
--]]

function Commands.now(): number
	return Clock()
end

--[[
    Sets whether the Moves received from now on leave unread each copy whose
    tick the ring holds with the same first copy, for a dev bench's before
    and after on one server. It is on from start
--]]

function Commands.useLazy(on: boolean)
	if type(on) ~= "boolean" then
		error(`Commands.useLazy takes true or false, not {on}`, 2)
	end

	Lazy = on
end

--[[
    Whether lazy decode is on, for a dev bench's lines on its before and
    after
--]]

function Commands.lazyOn(): boolean
	return Lazy
end

--[[
    How many commands lazy decode has passed over unread since start, a
    running count a dev bench reads before and after
--]]

function Commands.skipped(): number
	return Skipped
end

--[[
    Files each command of a Move as Volt's Move listener delivers it by the
    tick it belongs to: a first copy up to ticks.ahead past the newest tick
    stepped waits for its tick, one further ahead is dropped, and one whose
    tick has run is discarded, its jump and crouch presses and its carried
    fields kept for the next real command. A later copy that differs from
    the first is ignored and reported, and one the same is not read again
    while lazy decode is on, its check kept in place of the first's when
    its Move is not older than the newest heard. A Move whose game fields
    fail their declarations is refused whole, its acknowledgments included

    @ arrived | the clock when Volt delivered the Move, Commands.now() when left out
--]]

function Commands.receive(
	connection: Connection,
	command: number,
	acknowledged: number,
	received: number,
	delay: number,
	wires: { Wire },
	arrived: number?
)
	local layout: Layout? = Compiled
	if not layout then
		error("Commands.receive ran before Commands.start", 2)
	end

	local intake: Intake = Ring.intakeOf(connection, Size)

	local now: number? = Now
	local failed: number?, marked: number =
		Filing.decode(intake, now, Lazy, command, acknowledged, received, delay, wires, layout)
	Skipped += marked

	if failed then
		Reports.fire(connection.player, "schema", failed)

		return
	end

	-- A Move that arrives behind a newer one knows no more than it did, so the newest acknowledgment stands
	local newer: number = Sequence.difference(acknowledged, intake.acknowledged)
	if newer > 0 then
		intake.acknowledged = acknowledged
		intake.received = received
	elseif newer == 0 then
		intake.received = bit32.bor(intake.received, received)
	end

	if newer >= 0 then
		intake.delay = delay
	end

	-- Until a tick has run there is none to file a command against
	if now == nil then
		return
	end

	Filing.file(connection, intake, now, wires, arrived or Clock(), newer, marked)
end

--[[
    The command a connection's body steps on a tick, whether it is a
    stand-in, and how long it waited in the queue, in simulation ticks with
    their fraction from its arrival to the tick's first take, at most
    ticks.queueWait and 0 for a stand-in. The command is the queue's own
    table, good until the connection's next take
--]]

function Commands.take(connection: Connection, tick: number): (Command, boolean, number)
	if not Compiled then
		error("Commands.take ran before Commands.start", 2)
	elseif type(tick) ~= "number" or tick % 1 ~= 0 then
		error(`Commands.take takes a whole tick, not {tick}`, 2)
	end

	local intake: Intake = Ring.intakeOf(connection, Size)

	local now: number = Now or tick
	local full: number = now + Sequence.difference(tick, now)
	if Now == nil or full > now then
		Now = full
		TookAt = Clock()
	end

	local taken: number? = intake.taken
	if taken ~= nil and full <= taken then
		error(`Commands.take ran for tick {tick}, which is not after the last tick it took for this connection`, 2)
	end

	intake.taken = full

	local held: Slot = intake.slots[full % Size + 1]
	if held.full == full and held.status == "queued" then
		return Running.takeReal(connection, intake, held, full, TookAt)
	end

	return Running.takeStandIn(connection, intake, full)
end

--[[
    The newest relay sequence the client received and the mask of the 16
    before it, bit 0 for the one just before, both 0 until a Move arrives
--]]

function Commands.acknowledged(connection: Connection): (number, number)
	local intake: Intake? = Intakes[connection]
	if not intake then
		return 0, 0
	end

	return intake.acknowledged, intake.received
end

--[[
    The interpolation delay in milliseconds the client's newest Move gave,
    which a shot's rewind reads, 0 until a Move arrives
--]]

function Commands.delay(connection: Connection): number
	local intake: Intake? = Intakes[connection]
	if not intake then
		return 0
	end

	return intake.delay
end

--[[
    The look of the newest command the client sent, on the ground: its base
    yaw turned by its head offset, held to the head cone, as a unit vector,
    which the relay's view cone reads. Nil until a command is filed
--]]

function Commands.look(connection: Connection): vector?
	local intake: Intake? = Intakes[connection]
	if not intake then
		return nil
	end

	return intake.look
end

--[[
    How many commands wait for ticks after the newest one stepped, the
    queue depth OwnerState carries
--]]

function Commands.depth(connection: Connection): number
	local intake: Intake? = Intakes[connection]
	local now: number? = Now
	if not intake or now == nil then
		return 0
	end

	local depth: number = 0
	for full: number = now + 1, now + Ahead do
		local held: Slot = intake.slots[full % Size + 1]
		if held.full == full and held.status == "queued" then
			depth += 1
		end
	end

	return depth
end

--[[
    The check kept with the command of a number, the hash of the state its
    client predicted after it, 0 for none, while the ring still holds that
    command and its tick ran it. Nil for a tick that ran a stand-in, a
    command late, dropped or not yet run, and one the ring no longer holds
--]]

function Commands.check(connection: Connection, number: number): number?
	local intake: Intake? = Intakes[connection]
	local now: number? = Now
	if not intake or now == nil then
		return nil
	end

	local full: number = now + Sequence.difference(number, now)
	local held: Slot = intake.slots[full % Size + 1]
	if held.full ~= full or held.status ~= "ran" then
		return nil
	end

	return held.check
end

--[[
    Drops every command waiting for its tick, and every press a discarded
    command would carry, as a teleport does. A later copy of a dropped
    command is still a copy, so it never comes back into the queue
--]]

function Commands.drop(connection: Connection)
	local intake: Intake? = Intakes[connection]
	if not intake then
		return
	end

	for _, held: Slot in intake.slots do
		if held.status == "queued" then
			held.status = "dropped"
		elseif held.status == "late" then
			held.status = "spent"
		end
	end
end

--[[
    Forgets everything kept for a connection that left
--]]

function Commands.remove(connection: Connection)
	Intakes[connection] = nil
end

return Commands
