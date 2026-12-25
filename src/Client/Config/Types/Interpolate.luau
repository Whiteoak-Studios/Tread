--[[
    The interpolation's members: the functions each of its files defines,
    one part per file, and their join, beside the settings and callback
    types its callers name
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Parent.Codec.Block)
local Command = require(script.Parent.Parent.Parent.Parent.Codec.Command)
local Fields = require(script.Parent.Parent.Parent.Parent.Codec.Fields)
local Reliable = require(script.Parent.Parent.Parent.Parent.Codec.Reliable)
local State = require(script.Parent.Parent.Parent.Parent.Step.State)

type Entry = Reliable.Entry
type Footstep = Block.Footstep
type Kind = Block.Kind
type Layout = Fields.Layout
type Limits = Command.Limits
type State = State.State
type Values = State.Values
type World = State.World

-- The client settings' interpolation block, in seconds and shares of real time
export type Settings = {
	delay: number, -- The render delay's floor, where it starts
	delayMax: number, -- Its ceiling, past which the render time snaps
	scaleMin: number, -- The time scale's range
	scaleMax: number,
}

-- The shared table's rates, in Hz
export type Rates = {
	simulation: number,
	relay: number,
}

export type RevealCallback = (slot: number, kind: Kind, player: Instance?, outfit: Values, held: Values?) -> ()
export type HideCallback = (slot: number, frozen: boolean) -> ()
export type DressCallback = (slot: number, outfit: Values) -> ()
export type HoldCallback = (slot: number, held: Values?) -> ()
export type FootstepCallback = (step: Footstep) -> ()

export type Own = {
	start: (settings: Settings, rates: Rates, limits: Limits, layout: Layout, world: World) -> (),
	received: () -> (number, number),
	frame: (dt: number) -> (),
	renderTime: () -> number,
	delay: () -> number,
}

export type Sample = {
	fall: (
		from: vector,
		fromYaw: number,
		to: vector,
		toYaw: number,
		start: number,
		tick: number,
		gravity: number
	) -> (vector, number),
	lying: (into: State) -> (),
	sample: (
		ticks: buffer,
		records: buffer,
		base: number,
		head: number,
		count: number,
		at: number,
		into: State
	) -> (boolean, number, number, number),
	pose: (slot: number, into: State) -> (boolean, number, number, number),
}

export type Intake = {
	receive: (data: buffer) -> (),
	withheld: (data: buffer) -> (),
	slots: (entries: { Entry }) -> (),
}

export type Roster = {
	isWithheld: (slot: number) -> boolean,
	restart: (tick: number) -> (),
	revealOpen: () -> (),
	occupant: (slot: number) -> (Instance?, Values, Values?),
	death: (
		character: number,
		body: number,
		pushX: number,
		pushY: number,
		pushZ: number
	) -> (number, number, vector, number),
}

export type Signals = {
	onReveal: (callback: RevealCallback) -> () -> (),
	onHide: (callback: HideCallback) -> () -> (),
	onDress: (callback: DressCallback) -> () -> (),
	onHold: (callback: HoldCallback) -> () -> (),
	onFootstep: (callback: FootstepCallback) -> () -> (),
}

-- Their join, written as one table of each part's members, since the new solver refuses an intersection of the parts
-- where a caller's own table type names members of two parts, as the G5 instrument's does
export type Interpolate = {
	start: index<Own, "start">,
	received: index<Own, "received">,
	frame: index<Own, "frame">,
	renderTime: index<Own, "renderTime">,
	delay: index<Own, "delay">,
	fall: index<Sample, "fall">,
	lying: index<Sample, "lying">,
	sample: index<Sample, "sample">,
	pose: index<Sample, "pose">,
	receive: index<Intake, "receive">,
	withheld: index<Intake, "withheld">,
	slots: index<Intake, "slots">,
	isWithheld: index<Roster, "isWithheld">,
	restart: index<Roster, "restart">,
	revealOpen: index<Roster, "revealOpen">,
	occupant: index<Roster, "occupant">,
	death: index<Roster, "death">,
	onReveal: index<Signals, "onReveal">,
	onHide: index<Signals, "onHide">,
	onDress: index<Signals, "onDress">,
	onHold: index<Signals, "onHold">,
	onFootstep: index<Signals, "onFootstep">,
}

return {}
