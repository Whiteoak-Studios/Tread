--[[
    One bot's client side of Tread's scope: a command each tick from its
    program, with its Moves, its faults and cheat, and what it hears and
    acknowledges merged on from the files beside it
--]]

--!strict
local Bot = {}
Bot.__index = Bot

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Root = Packages.Tread
local Block = require(Root.Codec.Block)
local Command = require(Root.Codec.Command)
local Constants = require(Root.Constants)
local Fields = require(Root.Codec.Fields)
local Move = require(Root.Codec.Move)
local State = require(Root.Step.State)

local Hearing = require(script.Hearing)
local Moves = require(script.Moves)
local Programs = require(ServerScriptService.Server.Bots.Programs)
local Seeded = require(ServerScriptService.Server.Bots.Seeded)
local Types = require(script.Parent.Config.Types.Bot)

local MAX_COMMANDS: number = Constants.MAX_COMMANDS
local WRAP: number = Constants.U16_VALUES -- A command number is a u16
local DELAY_LIMIT: number = 2 ^ 8 - 1 -- The most milliseconds the Move's u8 delay holds
local MILLISECONDS: number = require(ReplicatedStorage.Shared.Dev.Frames).MILLISECONDS -- A second's

type Cheat = Types.Cheat
type Context = Types.Context
type Faults = Types.Faults
type Fields = Types.Fields
type Hold = Types.Hold
type Measure = Types.Measure
type Network = Types.Network
type Queued = Types.Queued
type Recovery = Types.Recovery
type Self = Types.Bot
type Steer = Programs.Steer
type Values = State.Values

-- What the scope's other events are heard with, so none of them ever queues for a listener
local function ignore() end

--[[
    What every bot of a server encodes with, from the shared table: its
    declarations compiled, its limits, the lead its clock keeps, its rates,
    and the delay and game fields each Move carries
--]]

function Bot.context(shared: Tread.Shared, delay: number, fields: Values): Context
	return {
		layout = Fields.compile(shared.fields),
		limits = { lean = shared.step.lean, headCone = shared.step.headCone },
		lead = math.round((shared.ticks.leadMin + shared.ticks.leadMax) / 2),
		simulation = shared.rates.simulation,
		relay = shared.rates.relay,
		delay = math.clamp(math.round(delay * MILLISECONDS), 0, DELAY_LIMIT),
		fields = fields,
	}
end

--[[
    A bot on a client side of Tread's scope: it hears its OwnerState and
    the relay, ignores the rest, and sends its handshake. Its program fills
    each tick's command, and with none it sends only what it is handed. Its
    seed draws which of its Moves its faults lose. Handed its body, it
    steers alike whether an OwnerState or an acknowledgment came

    @ body | its character's state on the server, as Characters.stateOf gives it, or nil to read each OwnerState
--]]

function Bot.new(
	network: Network,
	context: Context,
	steer: Steer?,
	faults: Faults?,
	seed: number,
	body: State.State?
): Self
	local link: Faults = faults or { lag = 0, loss = 0, cheat = nil }
	if not (link.lag >= 0 and link.lag % 1 == 0) then
		error(`Bot.new takes a lag of whole ticks from 0, not {link.lag}`, 2)
	elseif not (link.loss >= 0 and link.loss < 1) then
		error(`Bot.new takes a loss from 0 up to but never 1, not {link.loss}`, 2)
	end

	local cheat: Cheat? = link.cheat
	if cheat and not (cheat.every > 0 and #cheat.lengths > 0 and #cheat.ahead > 0) then
		error(`Bot.new takes a {cheat.kind} cheat whose windows recur, each with a length and a reach ahead`, 2)
	end

	local fields: Fields = {
		_network = network,
		_context = context,
		_steer = steer,
		_faults = link,
		_seeded = Seeded.new(seed),
		_recent = {} :: { State.Command },
		_fresh = 0,
		_move = Move.new(),
		_relabeled = {} :: { State.Command },
		_queue = {} :: { Queued },
		_spare = {} :: { Move.Move },
		_acknowledged = 0,
		_mask = 0,
		_receiving = false,
		_owned = false,
		_body = body,
		_server = State.new(),
		_position = vector.zero,
		_block = Block.new(),
		_windows = 0,
		_closes = 0,
		_open = false,
		_start = nil :: vector?,
		_moved = 0,
		_stops = {} :: { () -> () },
		_live = true,
		_measure = {
			heard = 0,
			acks = 0,
			sent = 0,
			dropped = 0,
			held = 0,
			first = nil :: vector?,
			position = nil :: vector?,
			fastest = 0,
			holds = {} :: { Hold },
			uncrouched = 0,
			freeze = { ended = 0, recovered = 0, worst = 0 },
			stall = { ended = 0, recovered = 0, worst = 0 },
		},
		_stoodIn = false,
		_recovering = nil :: Recovery?,
		_since = 0,
		_at = vector.zero,
	}
	local self: Self = setmetatable(fields, Bot) :: any

	for name: string, handle: any in network.events do
		-- The client hears every event but the Move it sends
		local on: ((listener: (...any) -> ()) -> () -> ())? = handle.on
		if not on then
			continue
		end

		local listener: (...any) -> () = ignore
		if name == "Owner" then
			listener = function (data: buffer)
				self:_hearOwner(data)
			end
		elseif name == "Relay" then
			listener = function (data: buffer)
				self:_hearRelay(data)
			end
		end

		table.insert(self._stops, on(listener))
	end

	-- The scope's handshake goes out with the first flush
	network.flush()

	return self
end

-- Puts Tread's own fields of a reused command back at rest
local function rest(command: State.Command)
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
    One simulation tick, from the stage after the server's relay: the
    Moves due go out, its body is read as the server stepped it, the
    cheat's window opens or closes, the program makes the command for the
    tick its clock is on, and on a relay tick the Move is sent, lost or
    held as the faults have it
--]]

function Bot.tick(self: Self, tick: number)
	if not self._live then
		error("bot:tick ran on a bot already destroyed", 2)
	end

	self:_release(tick)

	local stoodIn: boolean = self._stoodIn
	self._stoodIn = false

	local body: State.State? = self._body
	if body then
		self:_read(body, tick, stoodIn)
	end

	local cheat: Cheat? = self._faults.cheat
	if cheat then
		self:_window(cheat, tick)
	end

	local steer: Steer? = self._steer
	if not steer then
		return
	end

	local context: Context = self._context
	local recent: { State.Command } = self._recent
	local command: State.Command = (#recent == MAX_COMMANDS and table.remove(recent)) or Command.new()

	rest(command)
	command.number = (tick + context.lead + self._faults.lag) % WRAP
	command.fields = context.fields

	-- Until its first OwnerState a bot knows nowhere its body stands, so it sends its inputs at rest
	if self._owned then
		steer(command, tick, self._position)
	end

	table.insert(recent, 1, command)
	self._fresh += 1

	local relayed: number = math.floor(tick * context.relay / context.simulation)
	if relayed ~= math.floor((tick - 1) * context.relay / context.simulation) then
		self:_send(tick)
	end
end

--[[
    Sends a Move of the commands handed, newest first and each numbered one
    below the one before, as the bot's own, with its acknowledgments, at
    once and past its faults, for a bot that mirrors another's commands
--]]

function Bot.send(self: Self, commands: { State.Command }, count: number)
	if not self._live then
		error("bot:send ran on a bot already destroyed", 2)
	end

	self:_encode(self._move, commands, count)
	self:_fire(self._move)
	self._network.flush()
end

-- Sends a render distance in whole studs over View, as the client handle announces its own, at once
function Bot.view(self: Self, distance: number)
	if not self._live then
		error("bot:view ran on a bot already destroyed", 2)
	end

	self._network.View.fire(distance)
	self._network.flush()
end

-- What the bot saw and did so far, its own table, which it goes on writing
function Bot.measure(self: Self): Measure
	return self._measure
end

-- Hears that the server stepped its body on a stand-in this tick, as the server's standIn report for it says
function Bot.stoodIn(self: Self)
	self._stoodIn = true
end

-- Hears that the server stood still for a stall on a tick, from which it waits to see its body move on its own command
function Bot.stalled(self: Self, tick: number)
	if not self._live then
		error("bot:stalled ran on a bot already destroyed", 2)
	end

	self:_begin(self._measure.stall, tick)
end

--[[
    Stops the bot: every listener disconnected and every held Move dropped.
    Its Volt bot and its character are its owner's to remove
--]]

function Bot.destroy(self: Self)
	if not self._live then
		error("bot:destroy ran on a bot already destroyed", 2)
	end

	self._live = false

	for _, stop: () -> () in self._stops do
		stop()
	end

	table.clear(self._stops)
	table.clear(self._queue)
end

local _: Types.Own, _: Types.Moves, _: Types.Hearing = Bot, Moves, Hearing
local _: typeof(Moves), _: typeof(Hearing) = {} :: Types.Moves, {} :: Types.Hearing

-- A bot's Moves and what it hears are defined in the files beside this one, and a name defined twice is a bug
local parts: { any } = { Moves, Hearing }

for _, part in parts do
	for name: string, method in part do
		assert(Bot[name] == nil, `Bot.{name} is defined twice`)
		Bot[name] = method
	end
end

return Bot
