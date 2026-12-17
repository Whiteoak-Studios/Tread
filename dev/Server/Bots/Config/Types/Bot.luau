--[[
    A bot's types: what every bot of a server encodes with, its cheat and
    faults, what it measures, and its instance type, its fields and the
    methods each of its files defines, one part per file
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Root = Packages.Tread
local Block = require(Root.Codec.Block)
local Command = require(Root.Codec.Command)
local Fields = require(Root.Codec.Fields)
local Move = require(Root.Codec.Move)
local State = require(Root.Step.State)

local Config = require(ServerScriptService.Server.Bots.Config)
local Programs = require(ServerScriptService.Server.Bots.Programs)
local Seeded = require(ServerScriptService.Server.Bots.Seeded)

type Layout = Fields.Layout
type Limits = Command.Limits
type Steer = Programs.Steer
type Values = State.Values

-- The generated client module a bot's client side sends and hears on
export type Network = typeof(require(Root.Network.Client))

-- What every bot of one server encodes with: the shared table's declarations and limits, its clock and its rates
export type Context = {
	layout: Layout,
	limits: Limits,
	lead: number, -- Ticks past the server's tick a command is numbered for, the middle of the shared table's band
	simulation: number, -- Ticks a second
	relay: number, -- Relay ticks a second, one Move each
	delay: number, -- The interpolation delay each Move reports, milliseconds
	fields: Values, -- Each command's game fields
}

-- A cheat's windows: when each opens, how long it lasts, and for a relabel how far ahead it renumbers
export type Cheat = {
	kind: Config.Cheat,
	every: number, -- Ticks from one window's start to the next
	phase: number, -- The tick, inside every, each window starts on
	lengths: { number }, -- Ticks each window lasts, taken in turn
	ahead: { number }, -- Ticks past its clock a relabel renumbers by, taken in turn
}

-- What a bot's link does to its Moves on their way
export type Faults = {
	lag: number, -- Ticks each Move is held before it goes, 0 for none
	loss: number, -- The share of Moves dropped, from 0 up to but never 1
	cheat: Cheat?,
}

-- One lag switch's or relabel's hold: its ticks, and how far across the ground the server moved the body meanwhile
export type Hold = {
	ticks: number,
	moved: number,
}

-- One kind of fault's ends: how many, after how many the body moved on a command of the bot's own, never a stand-in,
-- and the most ticks from an end to that move
export type Recovery = {
	ended: number,
	recovered: number,
	worst: number,
}

-- What a bot saw and did, which the harness reads for its run's lines
export type Measure = {
	heard: number, -- OwnerStates heard, acknowledgments among them
	acks: number, -- Acknowledgments heard in place of an OwnerState
	sent: number, -- Moves handed to Volt
	dropped: number, -- Moves the faults or the cheat dropped
	held: number, -- Moves held back before they went
	first: vector?, -- Where the first OwnerState put the body
	position: vector?, -- Where the newest put it
	fastest: number, -- The fastest the body crossed the ground, studs a second, by its OwnerStates
	holds: { Hold },
	uncrouched: number, -- Ticks the server's body was not crouched on a command of the bot's that held crouch
	freeze: Recovery, -- Its freezes' ends
	stall: Recovery, -- The server's stalls' ends
}

-- A Move held back, and the tick it goes on, or nil for one a hold keeps until the hold ends
export type Queued = {
	move: Move.Move,
	due: number?,
}

export type Fields = {
	_network: Network,
	_context: Context,
	_steer: Steer?, -- nil for a bot that sends only what it is handed
	_faults: Faults,
	_seeded: Seeded.Seeded, -- Draws which Moves are lost
	_recent: { State.Command }, -- The newest commands made, newest first
	_fresh: number, -- Commands made since the last Move
	_move: Move.Move,
	_relabeled: { State.Command }, -- The commands a relabel resends, renumbered
	_queue: { Queued }, -- Moves held back, oldest first
	_spare: { Move.Move }, -- Moves sent from the queue, which the next held ones reuse
	_acknowledged: number, -- The newest relay sequence received
	_mask: number, -- The 16 before it
	_receiving: boolean, -- Whether a relay block has arrived
	_owned: boolean, -- Whether an OwnerState or an acknowledgment has said where the body stands
	_body: State.State?, -- The server's own state of the bot's body, nil for a bot handed none
	_server: State.State, -- With no body, the body's state as the newest full OwnerState gave it
	_position: vector, -- Where the body stood as the newest OwnerState or acknowledgment came, which it steers from
	_block: Block.Block, -- The newest relay block's sections
	_windows: number, -- The cheat's windows opened so far
	_closes: number, -- The tick the open window closes on, or the last one did
	_open: boolean,
	_start: vector?, -- Where the body stood as a hold began
	_moved: number, -- The farthest it has moved from there
	_stops: { () -> () }, -- Each listener's disconnect
	_live: boolean,
	_measure: Measure,
	_stoodIn: boolean, -- Whether the server stepped its body on a stand-in since its last tick, by its standIn report
	_recovering: Recovery?, -- The fault whose end it waits to see its body move after, nil for none
	_since: number, -- The tick that fault ended on
	_at: vector, -- Where its body stood at its last tick since
}

export type Own = {
	tick: (self: Bot, tick: number) -> (),
	send: (self: Bot, commands: { State.Command }, count: number) -> (),
	view: (self: Bot, distance: number) -> (),
	measure: (self: Bot) -> Measure,
	stoodIn: (self: Bot) -> (),
	stalled: (self: Bot, tick: number) -> (),
	destroy: (self: Bot) -> (),
}

export type Moves = {
	_encode: (self: Bot, move: Move.Move, commands: { State.Command }, count: number) -> (),
	_fire: (self: Bot, move: Move.Move) -> (),
	_send: (self: Bot, tick: number) -> (),
	_release: (self: Bot, tick: number) -> (),
	_window: (self: Bot, cheat: Cheat, tick: number) -> (),
}

export type Hearing = {
	_read: (self: Bot, body: State.State, tick: number, stoodIn: boolean) -> (),
	_begin: (self: Bot, recovery: Recovery, tick: number) -> (),
	_hearOwner: (self: Bot, data: buffer) -> (),
	_hearRelay: (self: Bot, data: buffer) -> (),
}

export type Bot = Fields & Own & Moves & Hearing

return {}
