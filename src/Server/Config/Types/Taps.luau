--[[
    The taps' types: what their callers name through them, the viewer a
    sink observes, and the members each of their files defines, one part a
    file, with the table the module returns, their join
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Parent.Codec.Block)
local Command = require(script.Parent.Parent.Parent.Parent.Codec.Command)
local Fields = require(script.Parent.Parent.Parent.Parent.Codec.Fields)
local Public = require(script.Parent.Parent.Parent.Parent.Step.Public)
local Slots = require(script.Parent.Parent.Parent.Slots)
local State = require(script.Parent.Parent.Parent.Parent.Step.State)
local Tap = require(script.Parent.Parent.Parent.Parent.Codec.Tap)
local Types = require(script.Parent.Parent.Parent.Parent.Types)

type Bot = Types.Bot
type Change = Types.Change
type Character = Types.Character
type Command = State.Command
type Layout = Fields.Layout
type Limits = Command.Limits
type PublicState = Public.State
type Reason = Tap.Reason
type Sink = Types.Sink

-- A player or one of Volt's bots, whose view a sink observes
export type Key = Player | Bot

-- What onCommand's and onReliable's callbacks are handed
export type Stepped = (
	character: Character,
	tick: number,
	command: Command,
	isStandIn: boolean,
	state: PublicState
) -> ()
export type Changed = (change: Change) -> ()

-- What the server handle starts the taps with: the compiled declarations, anti-ESP's reason a viewer is sent a
-- slot, and the relay's look and held item a slot wears
export type Settings = {
	layout: Layout,
	reason: (key: Key, slot: number) -> Reason,
	wearing: (slot: number) -> (buffer, buffer),
}

-- The flags the relay and the stages read before each tap, and the members Taps/init.luau defines
export type Own = {
	observing: boolean,
	commanding: boolean,
	reliable: boolean,
	start: (settings: Settings) -> (),
	observe: (viewer: Key, sink: Sink) -> () -> (),
	observeWithheld: (viewer: Key, sink: Sink) -> () -> (),
	onCommand: (callback: Stepped) -> () -> (),
	onReliable: (callback: Changed) -> () -> (),
	leave: (key: Key) -> (),
}

-- The members Taps/Frames.luau defines
export type Frames = {
	observes: (keys: { Key }, count: number) -> boolean,
	relayed: (keys: { Key }, count: number, block: Block.Block, data: buffer) -> (),
	withheld: (target: Key, block: Block.Block, data: buffer) -> (),
	owner: (key: Key, id: number, data: buffer, lag: number?, limits: Limits?) -> (),
	dropOwners: () -> (),
	stepped: (key: Key, command: Command) -> (),
	finish: (tick: number) -> (),
}

-- The members Taps/Changes.luau defines
export type Changes = {
	snapshot: () -> buffer,
	command: (character: Character, tick: number, command: Command, isStandIn: boolean, state: PublicState) -> (),
	slot: (slot: number, generation: number, previous: Slots.Entry?, current: Slots.Entry?) -> (),
	look: (slot: number, previous: buffer, current: buffer) -> (),
	held: (slot: number, previous: buffer, current: buffer) -> (),
	death: (slot: number, character: number, body: number, push: vector) -> (),
}

export type Taps = {
	observing: index<Own, "observing">,
	commanding: index<Own, "commanding">,
	reliable: index<Own, "reliable">,
	start: index<Own, "start">,
	observe: index<Own, "observe">,
	observeWithheld: index<Own, "observeWithheld">,
	onCommand: index<Own, "onCommand">,
	onReliable: index<Own, "onReliable">,
	leave: index<Own, "leave">,
	observes: index<Frames, "observes">,
	relayed: index<Frames, "relayed">,
	withheld: index<Frames, "withheld">,
	owner: index<Frames, "owner">,
	dropOwners: index<Frames, "dropOwners">,
	stepped: index<Frames, "stepped">,
	finish: index<Frames, "finish">,
	snapshot: index<Changes, "snapshot">,
	command: index<Changes, "command">,
	slot: index<Changes, "slot">,
	look: index<Changes, "look">,
	held: index<Changes, "held">,
	death: index<Changes, "death">,
}

return {}
