--[[
    The Characters files' shared types: the server's setup, the key a
    character is for, a target and a landing, and the NPC handle's instance
    type, its fields and the methods its one file defines
--]]

--!strict
--!native
local Command = require(script.Parent.Parent.Parent.Parent.Codec.Command)
local Fields = require(script.Parent.Parent.Parent.Parent.Codec.Fields)
local NpcTypes = require(script.Parent.Npc)
local Public = require(script.Parent.Parent.Parent.Parent.Step.Public)
local State = require(script.Parent.Parent.Parent.Parent.Step.State)
local Types = require(script.Parent.Parent.Parent.Parent.Types)

type Body = Types.Body
type Bot = Types.Bot
type Character = Types.Character
type Command = State.Command
type Entry = Fields.Entry
type InnerNpc = NpcTypes.Npc
type Layout = Fields.Layout
type Limits = Command.Limits
type PublicState = Public.State
type Sleeper = Types.Sleeper
type World = State.World

-- A player or one of Volt's bots, which a character is for
export type Key = Player | Bot

-- What a death message is fired with to the keys it goes to: the dying slot's id, the body's, and the push's steps
export type SendDeath = (keys: { Key }, character: number, body: number, x: number, y: number, z: number) -> ()

-- The server's setup, from the context at start
export type Setup = {
	world: World,
	layout: Layout,
	limits: Limits, -- The lean and cone limits OwnerState counts its steps to
	headCone: number,
	beforeCommand: (character: Character, command: Command) -> (),
	sendOwner: (key: Key, data: buffer) -> (),
	sendDeath: SendDeath,
	simulationRate: number, -- Hz
	relayRate: number,
	focusGroups: number, -- The shares the focus parts are moved in, one a relay tick, so each moves at the focus rate
	focusHolder: Camera, -- The server-only Camera the focus parts sit under
	bots: boolean, -- Whether the server settings give bots.rtt
	serverFields: { [string]: Entry }, -- The server-set declarations by name, which setField takes
	held: Fields.List, -- The held-item declarations, which a held item is checked against
}

-- What an NPC's handle holds: the NPC the step moves, and the slot and life its methods read and write the bodies by
export type NpcFields = {
	_inner: InnerNpc, -- The NPC the step moves
	_slot: number,
	_generation: number,
	_live: boolean, -- Until it dies or is destroyed
	_destroyed: boolean,
}

-- The NPC handle's methods, which Characters/Orders.luau defines
export type NpcOrders = {
	command: (self: Npc, command: Command) -> (),
	setAwake: (self: Npc, awake: boolean) -> (),
	getState: (self: Npc) -> PublicState,
	die: (self: Npc, push: Vector3?) -> Body,
	destroy: (self: Npc) -> (),
}

export type Npc = NpcFields & NpcOrders

export type Target = Character | Npc | Sleeper

-- A landing that counted, with the speed it met the ground at, the ground's material, water for one in water, and the
-- fall's apex
export type Landed = (target: Target, speed: number, material: Enum.Material, apex: number) -> ()

return {}
