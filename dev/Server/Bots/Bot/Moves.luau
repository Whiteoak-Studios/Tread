--[[
    A bot's Moves: each encoded and handed to Volt, the relay tick's Move
    lost, held or sent as its faults have it, the held ones let go on their
    tick, and its cheat's windows opened and closed
--]]

--!strict
local Moves = {}

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Root = Packages.Tread
local Command = require(Root.Codec.Command)
local Constants = require(Root.Constants)
local Move = require(Root.Codec.Move)
local Sequence = require(Root.Codec.Sequence)
local State = require(Root.Step.State)

local Config = require(ServerScriptService.Server.Bots.Config)
local Types = require(script.Parent.Parent.Config.Types.Bot)

local MAX_COMMANDS: number = Constants.MAX_COMMANDS
local MOVE_REPEATS: number = Constants.MOVE_REPEATS
local MOVE_STEPS: number = Constants.MOVE_STEPS
local WRAP: number = Constants.U16_VALUES -- A command number is a u16

type Bot = Types.Bot
type Cheat = Types.Cheat
type Context = Types.Context
type Faults = Types.Faults
type Measure = Types.Measure
type Queued = Types.Queued

-- Encodes count commands into a Move with the bot's acknowledgments and delay
function Moves._encode(self: Bot, move: Move.Move, commands: { State.Command }, count: number)
	local context: Context = self._context
	Move.encode(move, commands, count, self._acknowledged, self._mask, context.delay, context.layout, context.limits)
end

-- Hands a Move to Volt's Move as the client handle does, to go at the next flush
function Moves._fire(self: Bot, move: Move.Move)
	self._network.Move.fire(move.command, move.acknowledged, move.received, move.delay, move.commands)
	self._measure.sent += 1
end

--[[
    The relay tick's Move: every command made since the last and the ones
    before them it repeats, back as far as the numbers run on, then lost,
    held or sent as the faults and the cheat's open window have it
--]]

function Moves._send(self: Bot, tick: number)
	local recent: { State.Command } = self._recent
	local wanted: number = math.min(self._fresh + MOVE_REPEATS, MAX_COMMANDS)
	local count: number = 0

	self._fresh = 0

	-- The numbers run on unless a stage was skipped, and a Move carries only an unbroken run
	while count < math.min(wanted, #recent) do
		if count > 0 and Sequence.difference(recent[count].number, recent[count + 1].number) ~= 1 then
			break
		end

		count += 1
	end

	local faults: Faults = self._faults
	local cheat: Cheat? = faults.cheat
	local kind: Config.Cheat? = self._open and cheat and cheat.kind or nil
	local holding: boolean = kind == "lagSwitch" or kind == "relabel"
	local measure: Measure = self._measure

	if kind == "freeze" or kind == "crouchLoss" or (faults.loss > 0 and self._seeded:next() < faults.loss) then
		measure.dropped += 1

		return
	end

	if holding or faults.lag > 0 then
		local move: Move.Move = table.remove(self._spare) or Move.new()
		self:_encode(move, recent, count)

		-- A hold keeps its Moves until it ends, and lag keeps each its own ticks
		local due: number? = nil
		if not holding then
			due = tick + faults.lag
		end

		table.insert(self._queue, { move = move, due = due })
		measure.held += 1

		return
	end

	self:_encode(self._move, recent, count)

	-- A tamper's second copy of a command differs from the first copy the last Move carried
	if kind == "tamper" and count >= 2 then
		local wire: Command.Wire = self._move.commands[2]
		wire.moveX = wire.moveX < MOVE_STEPS and wire.moveX + 1 or wire.moveX - 1
	end

	self:_fire(self._move)
	self._network.flush()
end

-- Sends every held Move whose tick has come, oldest first, in one flush
function Moves._release(self: Bot, tick: number)
	local queue: { Queued } = self._queue
	local released: number = 0

	while queue[1] do
		local due: number? = queue[1].due
		if due == nil or due > tick then
			break
		end

		local queued: Queued = table.remove(queue, 1) :: Queued
		self:_fire(queued.move)
		table.insert(self._spare, queued.move)
		released += 1
	end

	if released > 0 then
		self._network.flush()
	end
end

-- Copies every input of one command into another, its game fields by reference, since a Move only reads them
local function copy(from: State.Command, into: State.Command)
	into.number = from.number
	into.forward = from.forward
	into.right = from.right
	into.jump = from.jump
	into.crouch = from.crouch
	into.sprint = from.sprint
	into.aim = from.aim
	into.yaw = from.yaw
	into.pitch = from.pitch
	into.lean = from.lean
	into.headYaw = from.headYaw
	into.headPitch = from.headPitch
	into.fields = from.fields
end

--[[
    Opens the cheat's window on its ticks and closes it once its length
    has passed. A hold that closes lets its Moves go: a lag switch's as they
    were, a relabel's commands renumbered ahead in one Move in their place
--]]

function Moves._window(self: Bot, cheat: Cheat, tick: number)
	if (tick - cheat.phase) % cheat.every == 0 and not self._open then
		self._windows += 1
		self._closes = tick + cheat.lengths[(self._windows - 1) % #cheat.lengths + 1]
		self._open = true
		self._start = self._measure.position
		self._moved = 0

		return
	end

	if not self._open or tick < self._closes then
		return
	end

	self._open = false

	if cheat.kind == "freeze" then
		self:_begin(self._measure.freeze, tick)
	end

	if cheat.kind ~= "lagSwitch" and cheat.kind ~= "relabel" then
		return
	end

	local length: number = cheat.lengths[(self._windows - 1) % #cheat.lengths + 1]
	table.insert(self._measure.holds, { ticks = length, moved = self._moved })

	if cheat.kind == "lagSwitch" then
		for _, queued: Queued in self._queue do
			queued.due = queued.due or tick
		end

		self:_release(tick)

		return
	end

	-- The held Moves go nowhere, and the newest commands go again, numbered ahead of the clock
	for _, queued: Queued in self._queue do
		if queued.due == nil then
			table.insert(self._spare, queued.move)
		end
	end

	for index: number = #self._queue, 1, -1 do
		if self._queue[index].due == nil then
			table.remove(self._queue, index)
		end
	end

	local recent: { State.Command } = self._recent
	local relabeled: { State.Command } = self._relabeled
	local ahead: number = cheat.ahead[(self._windows - 1) % #cheat.ahead + 1]
	local newest: number = (tick + self._context.lead + ahead) % WRAP

	for index: number = 1, #recent do
		local command: State.Command = relabeled[index] or Command.new()
		relabeled[index] = command
		copy(recent[index], command)
		command.number = (newest - (index - 1)) % WRAP
	end

	self:_encode(self._move, relabeled, #recent)
	self:_fire(self._move)
	self._network.flush()
end

return Moves
