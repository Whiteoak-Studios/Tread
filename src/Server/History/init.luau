--[[
    The server's hit history: a 24 B sample a body each relay tick, held for
    the history's length, the sample a hit test reads at a render time with
    its hit shapes placed, and the render time a shot rewinds to
--]]

--!strict
--!native
local Config = require(script.Parent.Parent.Config)
local Constants = require(script.Parent.Parent.Constants)
local Math = require(script.Parent.Parent.Step.Math)
local Merge = require(script.Parent.Parent.Functions.Merge)
local Read = require(script.Read)
local Ring = require(script.Ring)
local Sequence = require(script.Parent.Parent.Codec.Sequence)
local Shapes = require(script.Parent.Parent.Step.Shapes)
local State = require(script.Parent.Parent.Step.State)
local Store = require(script.Store)
local Types = require(script.Parent.Config.Types.History)

local TICK_WRAP: number = Constants.U16_VALUES -- The ticks a sample's u16 tick holds

type Posture = State.Posture
type ServerSettings = Config.ServerSettings
type Shapes = Shapes.Shapes
type Shared = Config.Shared

-- The types callers name through the history, which its types file holds
export type Shape = Types.Shape
export type Sample = Types.Sample
export type Lying = Types.Lying

local Postures: { [Posture]: Shapes } = Store.postures

-- The settings start reads
local SimulationRate: number = 0 -- Hz
local RelayRate: number = 0
local QueueWait: number = 0 -- Simulation ticks a shot's queue wait counts at most
local Ceiling: number = 0 -- Seconds
local RttCap: number = 0
local DelayMin: number = 0
local DelayMax: number = 0
local Extra: number = 0 -- Relay ticks
local Band: number = 0
local BandSigmas: number = 0
local BandMax: number = 0

local SendLag: number = 0 -- Seconds from a tick's take to the flush that sent its blocks, as History.sendLag set it

local History = {}

--[[
    Takes the settings the history reads: the shared table's rates, its
    queue-wait cap, its lean limit and its hit shapes, and the server
    settings' history length and rewind terms. It runs once, before any
    other call, on tables Config.server has already checked
--]]

function History.start(shared: Shared, server: ServerSettings)
	if Store.started then
		error("History.start runs once, and it has already run", 2)
	end

	SimulationRate = shared.rates.simulation
	RelayRate = shared.rates.relay
	QueueWait = shared.ticks.queueWait
	Store.leanLimit = shared.step.lean
	Store.capacity = math.ceil(server.history.seconds * RelayRate) + 1

	Ceiling = server.rewind.ceiling
	RttCap = server.rewind.rttCap
	DelayMin = server.rewind.delayMin
	DelayMax = server.rewind.delayMax
	Extra = server.rewind.extra
	Band = server.rewind.band
	BandSigmas = server.rewind.bandSigmas
	BandMax = server.rewind.bandMax

	local bend: number? = shared.hitShapes.bend
	Postures.Stand = Shapes.cross(shared.hitShapes.Stand, bend)
	Postures.Crouch = Shapes.cross(shared.hitShapes.Crouch, bend)
	Postures.Downed = Shapes.cross(shared.hitShapes.Downed, bend)

	Store.startedAt = os.clock()
	Store.started = true
end

-- A rewind's time or tick count, finite and not below 0
local function isTerm(value: number): boolean
	return Math.finite(value) and value >= 0
end

--[[
    The seconds a command's expected render time sits behind its tick: the
    round trip, the queue wait capped at ticks.queueWait, the delay clamped
    to the rewind's range and the send lag, the sum rewindFor reaches back by

    @ rtt | the connection's smoothed round trip, seconds
    @ wait | the simulation ticks the command waited in the queue
    @ delay | the client's reported interpolation delay, seconds
--]]

function History.lag(rtt: number, wait: number, delay: number): number
	if not Store.started then
		error("History.lag ran before History.start", 2)
	end

	return rtt + math.min(wait, QueueWait) / SimulationRate + math.clamp(delay, DelayMin, DelayMax) + SendLag
end

--[[
    Sets the seconds from a tick's take to the flush that sent its blocks,
    which History.lag adds, so a shot's expected render time, its reach and
    a tap frame's view lag sit that much further back. It is 0 from start
--]]

function History.sendLag(seconds: number)
	if not isTerm(seconds) then
		error(`History.sendLag takes the seconds as a finite number of 0 or more, not {seconds}`, 2)
	end

	SendLag = seconds
end

--[[
    The seconds of send lag History.lag adds, as History.sendLag last set
    them
--]]

function History.sendLagSeconds(): number
	return SendLag
end

--[[
    The render time a shot rewinds to in relay ticks, whether its claimed
    render time was inside the band, and the claim's offset from the
    expected time, which a band report carries. The expected time is the
    command's tick less its lag, the RTT, its capped queue wait, the clamped
    delay and the send lag; a claim inside the band is used as claimed, and
    one outside gives way to the expected time. The result is then held
    inside the rewind's cap and the history, never later than the command's
    tick or the newest sample. A simulation tick falls at relay tick tick *
    relay / simulation

    @ tick | the simulation tick the shot's command ran on
    @ rtt | the connection's smoothed round trip, seconds
    @ jitter | that round trip's standard deviation, seconds
    @ wait | the simulation ticks the command waited in the queue
    @ delay | the client's reported interpolation delay, seconds
    @ renderTime | the claimed render time in relay ticks, its whole ticks full or their low 16 bits
--]]

function History.rewindFor(
	tick: number,
	rtt: number,
	jitter: number,
	wait: number,
	delay: number,
	renderTime: number
): (number, boolean, number)
	if not Store.started then
		error("History.rewindFor ran before History.start", 2)
	elseif not Math.whole(tick) then
		error(`History.rewindFor takes the command's tick as a whole number of 0 or more, not {tick}`, 2)
	elseif not Math.finite(renderTime) then
		error(`History.rewindFor takes the claimed render time as a finite number, not {renderTime}`, 2)
	elseif not (isTerm(rtt) and isTerm(jitter) and isTerm(wait) and isTerm(delay)) then
		error(
			`History.rewindFor takes rtt, jitter, wait and delay of 0 or more, not {rtt}, {jitter}, {wait}, {delay}`,
			2
		)
	end

	local now: number = tick * RelayRate / SimulationRate
	local expected: number = now - History.lag(rtt, wait, delay) * RelayRate

	-- The claim's whole ticks unwrapped against the command's, so the low 16 bits of a shot field read as the full tick
	local base: number = math.floor(now)
	local whole: number = math.floor(renderTime)
	local claimed: number = base + Sequence.difference(whole % TICK_WRAP, base % TICK_WRAP) + (renderTime - whole)

	local width: number = math.min(Band + BandSigmas * jitter * RelayRate, BandMax)
	local offset: number = claimed - expected
	local inside: boolean = math.abs(offset) <= width
	local chosen: number = inside and claimed or expected

	-- The cap wins over the newest sample, which a read past it answers anyway
	local reach: number =
		math.min(Ceiling * RelayRate, History.lag(math.min(rtt, RttCap), wait, delay) * RelayRate + Extra)
	local earliest: number = now - reach
	local latest: number = now

	local present: number? = Store.present
	if present then
		earliest = math.max(earliest, present - Store.capacity + 1)
		latest = math.min(latest, present)
	end

	return math.max(math.min(chosen, latest), earliest), inside, offset
end

-- Every function a part lists is defined with its signature, and every function a file defines is listed
local _: Types.Own, _: Types.Ring, _: Types.Read = History, Ring, Read
local _: typeof(History), _: typeof(Ring), _: typeof(Read) =
	History :: Types.Own, Ring :: Types.Ring, Read :: Types.Read

-- Each sibling's functions join the module's table, and a name defined twice stops the load
Merge(History, { Ring, Read }, "History")

return History :: Types.History
