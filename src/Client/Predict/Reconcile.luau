--[[
    The owner's reconciliation: the first OwnerState starts the body, and
    each later one is held against its command's prediction, the body
    shifted inside the tolerance or replayed past it, with its callbacks told
--]]

--!strict
--!native
local Commands = require(script.Parent.Commands)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Draw = require(script.Parent.Draw)
local Sequence = require(script.Parent.Parent.Parent.Codec.Sequence)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)

local QUANTUM: number = Constants.POSITION_QUANTUM -- Studs each quantum of a tolerance stands for
local LEAN_STEPS: number = Constants.LEAN_STEPS
local WRAP: number = Constants.U16_VALUES -- The numbers a u16 command number or wire tick holds
local HELD_LIMIT: number = Store.HELD_LIMIT

type Entry = Store.Entry
type Listener = Store.Listener
type Run = Store.Run
type State = State.State
type Tolerances = Store.Tolerances

local Current: State = Store.current
local Previous: State = Store.previous
local Server: State = Store.server
local Held: { Entry } = Store.held
local Listeners: { Listener } = Store.listeners

local Reconcile = {}

-- A vector's length in studs, written out as the step writes its own
local function length(value: vector): number
	return math.sqrt(value.x * value.x + value.y * value.y + value.z * value.z)
end

-- Whether two tables of game values hold the same values, nested lists and groups included
local function same(a: State.Values, b: State.Values): boolean
	for key: string, value: any in a do
		local other: any = b[key]

		if type(value) == "table" then
			if type(other) ~= "table" or not same(value, other) then
				return false
			end
		elseif value ~= other then
			return false
		end
	end

	for key: string in b do
		if a[key] == nil then
			return false
		end
	end

	return true
end

-- A state's tolerance in quanta: a rider's, or its mode's, a crouch slide taking the ground's
local function toleranceOf(run: Run, state: State): number
	local tolerances: Tolerances = run.settings.tolerances

	if state.platform ~= 0 then
		return tolerances.Rider
	elseif state.mode == "Ground" or state.mode == "Slide" then
		return tolerances.Ground
	elseif state.mode == "Air" then
		return tolerances.Air
	elseif state.mode == "Swim" then
		return tolerances.Swim
	elseif state.mode == "Ladder" then
		return tolerances.Ladder
	end

	return tolerances.Mantle
end

--[[
    Whether the server's state for a command keeps its prediction: every
    position and velocity component, the apex and the last ground's height
    within the tolerance, and every other field, the game's blocks among
    them, the same
--]]

local function fits(run: Run, server: State, predicted: State, tolerance: number): boolean
	local at: vector, was: vector = server.position, predicted.position
	local velocity: vector, guessed: vector = server.velocity, predicted.velocity
	local limit: number = run.limits.lean

	return math.abs(at.x - was.x) <= tolerance
		and math.abs(at.y - was.y) <= tolerance
		and math.abs(at.z - was.z) <= tolerance
		and math.abs(velocity.x - guessed.x) <= tolerance
		and math.abs(velocity.y - guessed.y) <= tolerance
		and math.abs(velocity.z - guessed.z) <= tolerance
		and math.abs(server.apex - predicted.apex) <= tolerance
		and math.abs(server.groundHeight - predicted.groundHeight) <= tolerance
		and Draw.steps(server.facing) == Draw.steps(predicted.facing)
		and math.round(server.lean / limit * LEAN_STEPS) == math.round(predicted.lean / limit * LEAN_STEPS)
		and server.mode == predicted.mode
		and server.posture == predicted.posture
		and server.sprint == predicted.sprint
		and server.aim == predicted.aim
		and server.waterLevel == predicted.waterLevel
		and server.jumps == predicted.jumps
		and server.lands == predicted.lands
		and server.heavy == predicted.heavy
		and server.epoch == predicted.epoch
		and server.platform == predicted.platform
		and server.moveMode == predicted.moveMode
		and server.grounded == predicted.grounded
		and server.eyeHeight == predicted.eyeHeight
		and server.groundTicks == predicted.groundTicks
		and server.airTicks == predicted.airTicks
		and server.mantleTicks == predicted.mantleTicks
		and server.slideCooldown == predicted.slideCooldown
		and server.mantleRise == predicted.mantleRise
		and server.ladder == predicted.ladder
		and same(server.fields, predicted.fields)
		and same(server.block, predicted.block)
end

-- Whether a flag a large correction names flipped: grounded, posture, mode or the ridden platform
local function flips(server: State, predicted: State): boolean
	return server.grounded ~= predicted.grounded
		or server.posture ~= predicted.posture
		or server.mode ~= predicted.mode
		or server.platform ~= predicted.platform
end

-- Adds a shift's differences to one state: its position, velocity, apex and last ground's height
local function move(state: State, moved: vector, sped: vector, raised: number, lowered: number)
	state.position += moved
	state.velocity += sped
	state.apex += raised
	state.groundHeight += lowered
end

--[[
    Moves the body and every prediction after the server's command by the
    differences the server's state shows inside the tolerance, with no
    replay, each moved prediction's check taken again from where it moved
--]]

local function shift(run: Run, server: State, predicted: State)
	local moved: vector = server.position - predicted.position
	local sped: vector = server.velocity - predicted.velocity
	local raised: number = server.apex - predicted.apex
	local lowered: number = server.groundHeight - predicted.groundHeight
	if moved == vector.zero and sped == vector.zero and raised == 0 and lowered == 0 then
		return
	end

	move(Current, moved, sped, raised, lowered)
	move(Previous, moved, sped, raised, lowered)
	Store.searched = false

	for _, entry: Entry in Held do
		if entry.predicted and Sequence.difference(entry.command.number, server.command) > 0 then
			move(entry.state, moved, sped, raised, lowered)
			entry.check = Commands.checkOf(run, entry.state)
		end
	end
end

--[[
    Resets the body to the server's state and replays every command after
    the server's from it, each with the check of its new prediction. A step
    that throws ends the replay, and the body snaps to the server's state,
    leaves that command and every later one with no prediction or check, and
    gives false
--]]

local function replay(run: Run): boolean
	State.copy(Server, Current)
	State.copy(Server, Previous)
	Store.searched = false

	local ran: number = Server.command
	for index: number, entry: Entry in Held do
		if Sequence.difference(entry.command.number, ran) <= 0 then
			continue
		end

		entry.predicted = Commands.advance(run, entry.command)
		if not entry.predicted then
			State.copy(Server, Current)
			State.copy(Server, Previous)

			for later: number = index, #Held do
				Held[later].predicted = false
				Held[later].check = 0
			end

			return false
		end

		State.copy(Current, entry.state)
		entry.check = Commands.checkOf(run, entry.state)
	end

	return true
end

-- Runs where a callback's error was raised, so its warning keeps the callback's stack
local function warnFailure(message: unknown)
	warn(`A correction callback threw, and the other callbacks still ran: {debug.traceback(tostring(message), 2)}`)
end

--[[
    Tells every correction callback of a replay. Each runs under its own
    xpcall, so one that throws is warned with its stack and stops neither
    the others nor the reconciliation
--]]

local function fire(size: number, flagged: boolean)
	-- A copy, so a callback connected mid-fire waits for the next replay and one disconnected mid-fire is skipped
	for _, listener: Listener in table.clone(Listeners) do
		if listener.connected then
			xpcall(listener.callback, warnFailure, size, flagged)
		end
	end
end

--[[
    Starts the body from the first OwnerState: the server's state, the next
    command numbered one past the server's, or past where an earlier body's
    numbers have run on to, and each number read as running on the server
    tick this one names for it. The round trip is unknown, so the clock
    searches for its lead as when an empty queue proves a trip wrong, and
    judges nothing until the server's tick reaches its first command
--]]

function Reconcile.adopt(run: Run)
	Store.body = true
	State.copy(Server, Current)
	State.copy(Server, Previous)
	Store.searched = false

	-- A number an earlier body sent is never sent again, since the server may still hold that body's command for it,
	-- and past the trip and lead of any playable link no earlier command can still be in flight
	local ahead: number = Sequence.difference(Store.newest, Server.command)
	if not Store.numbered or ahead <= 0 or ahead > HELD_LIMIT then
		Store.newest = Server.command
	end

	Store.acked = Server.command
	Store.tickOffset = Sequence.difference(Server.command, Server.tick)
	Store.lookYaw = Current.facing
	Store.lookPitch = 0

	-- With no round trip known to forget, the search's limit is the queue's reach alone
	Store.searching = true
	Store.moved = false
	Store.landing = false
	Store.easing = false
	Store.floor = 0
	Store.ceiling = math.huge
	Store.limit = run.settings.ticks.ahead
	Store.settle = (Store.newest + 1) % WRAP
end

--[[
    Holds the prediction to the server's state for the command it ran:
    inside the state's tolerance the body shifts, and past it, or with no
    prediction to hold it to, the body replays from the server's state. The
    drawn body carries over in the visual error offset, which snaps past the
    game's snap, and the callbacks hear the size and whether a flag flipped
--]]

function Reconcile.reconcile(run: Run)
	local predicted: State? = nil
	for _, entry: Entry in Held do
		if entry.predicted and entry.command.number == Server.command then
			predicted = entry.state
		end
	end

	local size: number = 0
	local flagged: boolean = true
	if predicted then
		if fits(run, Server, predicted, toleranceOf(run, Server) * QUANTUM) then
			shift(run, Server, predicted)

			return
		end

		size = length(Server.position - predicted.position)
		flagged = flips(Server, predicted)
	end

	-- A number the server already ran is late for good, so the next is numbered past it
	if Sequence.difference(Server.command, Store.newest) > 0 then
		Store.newest = Server.command
	end

	local teleported: boolean = Server.epoch ~= Current.epoch
	local before: vector = Draw.place()
	local clean: boolean = replay(run)
	local jump: vector = before - Draw.place()
	Store.correction += jump

	if not predicted then
		size = length(jump)
	end

	if teleported or not clean or length(Store.correction) > run.settings.smoothing.snap then
		Store.correction = vector.zero
	end

	fire(size, flagged)
end

return Reconcile
