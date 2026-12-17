--[[
    The history's members: the functions each of its files defines, one
    part per file, and their join, beside the sample types its callers name
--]]

--!strict
--!native
local Config = require(script.Parent.Parent.Parent.Parent.Config)
local Shapes = require(script.Parent.Parent.Parent.Parent.Step.Shapes)
local State = require(script.Parent.Parent.Parent.Parent.Step.State)

type Posture = State.Posture
type ServerSettings = Config.ServerSettings
type Shared = Config.Shared
type State = State.State

-- One capsule of a hit shape, on the step's vector: in the character's own space, or placed in the world
export type Shape = Shapes.Shape

-- A body's state at a render time for a hit test. Each slot has one, rewritten by the next sampleAt for the slot
export type Sample = {
	epoch: number,
	position: vector, -- The feet, in world coordinates, or in its platform's frame while it rides one
	platform: number, -- The ridden platform's id, 0 for none
	yaw: number, -- Radians
	posture: Posture, -- The posture whose shapes are placed: Crouch for a swimmer and Downed for a lying sleeper
	body: Shape, -- The body capsule, placed in the frame its position is in
	zones: { [string]: Shape }, -- The zone capsules by name, placed the same way
}

-- What a woken sleeper's lying sample holds, which a sleeper's own Sample gives
export type Lying = {
	epoch: number,
	position: vector,
	platform: number,
	yaw: number,
}

export type Own = {
	start: (shared: Shared, server: ServerSettings) -> (),
	lag: (rtt: number, wait: number, delay: number) -> number,
	sendLag: (seconds: number) -> (),
	sendLagSeconds: () -> number,
	rewindFor: (
		tick: number,
		rtt: number,
		jitter: number,
		wait: number,
		delay: number,
		renderTime: number
	) -> (number, boolean, number),
}

export type Ring = {
	write: (slot: number, tick: number, state: State, pitch: number, platformAt: vector?) -> (),
	seed: (slot: number, tick: number, lying: Lying) -> (),
	clear: (slot: number) -> (),
	bytes: () -> number,
}

export type Read = {
	sampleAt: (slot: number, renderTime: number) -> Sample?,
	lying: (slot: number, position: vector, yaw: number, epoch: number) -> Sample,
}

export type History = {
	start: index<Own, "start">,
	lag: index<Own, "lag">,
	sendLag: index<Own, "sendLag">,
	sendLagSeconds: index<Own, "sendLagSeconds">,
	rewindFor: index<Own, "rewindFor">,
	write: index<Ring, "write">,
	seed: index<Ring, "seed">,
	clear: index<Ring, "clear">,
	bytes: index<Ring, "bytes">,
	sampleAt: index<Read, "sampleAt">,
	lying: index<Read, "lying">,
}

return {}
