--[[
    The owner's commands: each simulation tick's command sampled, numbered
    and stepped with its prediction's check, the Move sent when a relay tick
    comes due, and the commands the server ran released
--]]

--!strict
--!native
local Command = require(script.Parent.Parent.Parent.Codec.Command)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Contacts = require(script.Parent.Contacts)
local Hash = require(script.Parent.Parent.Parent.Codec.Hash)
local Math = require(script.Parent.Parent.Parent.Step.Math)
local Move = require(script.Parent.Parent.Parent.Codec.Move)
local OwnerState = require(script.Parent.Parent.Parent.Codec.OwnerState)
local Sequence = require(script.Parent.Parent.Parent.Codec.Sequence)
local State = require(script.Parent.Parent.Parent.Step.State)
local Step = require(script.Parent.Parent.Parent.Step)
local Store = require(script.Parent.Store)

local MAX_COMMANDS: number = Constants.MAX_COMMANDS
local MOVE_REPEATS: number = Constants.MOVE_REPEATS
local OWNER_ACK_BYTES: number = Constants.OWNER_ACK_BYTES
local WRAP: number = Constants.U16_VALUES -- The numbers a u16 command number or wire tick holds
local DELAY_LIMIT: number = 2 ^ 8 - 1 -- The most milliseconds the Move's u8 delay holds
local MILLISECONDS: number = Math.MILLISECONDS -- A second's
local HELD_LIMIT: number = Store.HELD_LIMIT

type Command = State.Command
type Entry = Store.Entry
type Pressed = State.Pressed
type Run = Store.Run
type Settings = Store.Settings
type State = State.State
type Wire = Command.Wire
type World = State.World

local Current: State = Store.current
local Previous: State = Store.previous
local Held: { Entry } = Store.held
local Spare: { Entry } = Store.spare
local Outgoing: { Command } = Store.outgoing
local Checks: { number } = Store.checks
local Outbound: Move.Move = Store.outbound
local Scratch: Wire = Store.scratch
local Written: buffer = Store.written
local Last: Pressed = Store.last

local Commands = {}

-- An entry to make a command in, a released one when there is one
local function take(): Entry
	local entry: Entry? = table.remove(Spare)
	if entry then
		return entry
	end

	return { command = Command.new(), state = State.new(), predicted = false, check = 0 }
end

-- Puts Tread's own fields of a reused command back at rest, so a field the sample leaves alone carries nothing old
local function rest(command: Command)
	command.forward = 0
	command.right = 0
	command.jump = false
	command.crouch = false
	command.sprint = false
	command.aim = false
	command.yaw = 0
	command.pitch = 0
	command.lean = 0
	command.headYaw = 0
	command.headPitch = 0
end

--[[
    Steps the body one tick on a command, on the server tick its number
    runs on, keeping the state before it as the previous tick. A step that
    throws leaves the body where it was, warns and gives false
--]]

function Commands.advance(run: Run, command: Command): boolean
	local world: World = run.world
	world.tick = (command.number - Store.tickOffset) % WRAP
	State.copy(Current, Previous)
	Store.searched = false

	local drawn: { State } = world.bodies
	if #drawn > 0 then
		world.bodies = Contacts.bodies(world, Current)
	end

	local stepped: boolean, failure: unknown = pcall(Step.advance, Current, command, world)
	if world.bodies ~= drawn then
		table.clear(world.bodies)
		world.bodies = drawn
	end

	if not stepped then
		State.copy(Previous, Current)
		warn(`Predict's step threw on command {command.number}: {failure}`)
	end

	return stepped
end

--[[
    A prediction's check: the hash of the bytes OwnerState writes for it
    past the command, tick and depth, the bytes the server's own state
    writes alike when the two agree. A state OwnerState can't hold, such as
    a rule-state value past its declaration, has no check, so 0
--]]

function Commands.checkOf(run: Run, state: State): number
	local wrote: boolean, length: unknown = pcall(OwnerState.write, state, Written, 0, run.settings.layout, run.limits)
	if not wrote then
		return 0
	end

	return Hash.range(Written, OWNER_ACK_BYTES, (length :: number) - OWNER_ACK_BYTES)
end

--[[
    Releases the oldest commands the server ran once no Move repeats them,
    and any past the held limit
--]]

function Commands.release()
	while
		#Held > HELD_LIMIT or (#Held > MAX_COMMANDS and Sequence.difference(Held[1].command.number, Store.acked) <= 0)
	do
		local entry: Entry? = table.remove(Held, 1)
		if entry then
			entry.predicted = false
			table.insert(Spare, entry)
		end
	end
end

--[[
    Makes this tick's command: the game's sample, a trip through the wire
    and back so the step runs the numbers the server will read, the next
    number, its presses against the previous command's levels, and the
    body stepped on it, with the check of where it stepped to
--]]

local function issue(run: Run)
	local settings: Settings = run.settings
	local entry: Entry = take()
	local command: Command = entry.command

	rest(command)
	settings.sample(command)
	Command.write(command, Scratch, settings.layout, run.limits)

	local failed: number? = Command.read(Scratch, command, settings.layout, run.limits)
	if failed then
		error(`The sampled command's game fields read back failing at field {failed}`)
	end

	Store.newest = (Store.newest + 1) % WRAP
	Store.numbered = true
	command.number = Store.newest

	local pressed: Pressed = command.pressed
	pressed.jump = command.jump and not Last.jump
	pressed.crouch = command.crouch and not Last.crouch
	pressed.sprint = command.sprint and not Last.sprint
	pressed.aim = command.aim and not Last.aim
	Last.jump = command.jump
	Last.crouch = command.crouch
	Last.sprint = command.sprint
	Last.aim = command.aim

	entry.predicted = Commands.advance(run, command)
	entry.check = 0
	if entry.predicted then
		State.copy(Current, entry.state)
		entry.check = Commands.checkOf(run, entry.state)
	end

	table.insert(Held, entry)
	Store.fresh += 1
	Store.issued = true
	Commands.release()
end

--[[
    Sends the Move: every command made since the last one and the ones
    before them it repeats, newest first and back only as far as the
    numbers run without a skip, each with its prediction's check as it
    stands now, with the acknowledgments and the delay. With no command
    made since the last it carries those alone
--]]

local function sendMove(run: Run)
	local count: number = 0
	if Store.fresh > 0 then
		local wanted: number = math.min(Store.fresh + MOVE_REPEATS, MAX_COMMANDS)
		local expected: number = Store.newest

		for index: number = #Held, 1, -1 do
			local entry: Entry = Held[index]
			if count >= wanted or entry.command.number ~= expected then
				break
			end

			count += 1
			Outgoing[count] = entry.command
			Checks[count] = entry.check
			expected = (expected - 1) % WRAP
		end
	end

	Store.fresh = 0

	local settings: Settings = run.settings
	local sequence: number, mask: number = run.acknowledged()
	local delay: number = math.clamp(math.round(settings.delay() * MILLISECONDS), 0, DELAY_LIMIT)
	Move.encode(Outbound, Outgoing, count, sequence, mask, delay, settings.layout, run.limits, Checks)
	run.send(Outbound)
end

--[[
    One tick of the client's clock: this tick's command, or none while a
    backward snap holds them, and the Move when a relay tick comes due
--]]

function Commands.tick(run: Run)
	if Store.hold > 0 then
		Store.hold -= 1
		State.copy(Current, Previous)
	else
		issue(run)
	end

	Store.relayDue += run.share
	if Store.relayDue >= (run.threshold or 1) then
		Store.relayDue -= run.threshold or math.floor(Store.relayDue)
		sendMove(run)
	end
end

return Commands
