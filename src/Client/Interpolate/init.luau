--[[
    Remote characters drawn at one render time behind the relay: each slot's
    8-record ring and the baselines its changes are rebuilt against, the
    delay, reveals, hides and looks, falls, footsteps and withheld blocks
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Codec.Block)
local Clock = require(script.Clock)
local Command = require(script.Parent.Parent.Codec.Command)
local Constants = require(script.Parent.Parent.Constants)
local Fields = require(script.Parent.Parent.Codec.Fields)
local Intake = require(script.Intake)
local Merge = require(script.Parent.Parent.Functions.Merge)
local Roster = require(script.Roster)
local Sample = require(script.Sample)
local Signals = require(script.Signals)
local State = require(script.Parent.Parent.Step.State)
local Store = require(script.Store)
local Stretches = require(script.Stretches)
local Types = require(script.Parent.Config.Types.Interpolate)

local SLOTS: number = Constants.SLOTS
local RECORD_BYTES: number = Constants.RECORD_BYTES
local RING: number = Store.RING
local TICK_BYTES: number = Store.TICK_BYTES
local PART_BYTES: number = Store.PART_BYTES
local WITHHELD_INTERVALS: number = 4 -- Relay intervals a withheld character goes unrefreshed before it is dropped

-- The most change records a block holds, each at least its header, which one block's rebuilt records take room for
local CHANGES: number = (Constants.MAX_RELAY_BYTES - Constants.RELAY_HEADER_BYTES) // Constants.CHANGE_HEADER_BYTES

type Kind = Block.Kind
type Layout = Fields.Layout
type Limits = Command.Limits
type World = State.World

-- The types callers name through the interpolation, which its types file holds
export type Settings = Types.Settings
export type Rates = Types.Rates
export type RevealCallback = Types.RevealCallback
export type HideCallback = Types.HideCallback
export type DressCallback = Types.DressCallback
export type HoldCallback = Types.HoldCallback
export type FootstepCallback = Types.FootstepCallback

-- What start was given that only the frame reads
local ScaleMin: number = 0
local ScaleMax: number = 0
local Rendering: boolean = false -- Whether a frame has set the render time

local Kinds: { [number]: Kind } = Store.kinds
local Hides: { [number]: number } = Store.hides
local Culled: { [number]: boolean } = Store.culled
local Frozen: { [number]: true } = Store.frozen
local Hiding: { number } = Store.hiding
local Withheld: { [number]: number } = Store.withheld

local Interpolate = {}

--[[
    Starts the render clock from the client settings' interpolation block
    and the shared table's rates, with the lean and head cone a record's
    last byte steps to and the compiled declarations a look entry's parts
    unpack against. It runs once

    @ world | the client's own, whose clock and gravity by tick a moved sleeper's fall is drawn under
--]]

function Interpolate.start(settings: Settings, rates: Rates, limits: Limits, layout: Layout, world: World)
	if Store.started then
		error("Interpolate.start runs once, and it has already run", 2)
	elseif type(world) ~= "table" then
		error(`Interpolate.start takes the client's World, not a {typeof(world)}`, 2)
	end

	Store.clientWorld = world
	Store.delayBase = settings.delay
	Store.delayMax = settings.delayMax
	ScaleMin = settings.scaleMin
	ScaleMax = settings.scaleMax
	Store.rate = rates.relay
	Store.simulationRate = rates.simulation
	Store.lookLimits = limits
	Store.declared = layout
	Store.delay = settings.delay

	Store.ringTicks = buffer.create(SLOTS * RING * TICK_BYTES)
	Store.ringRecords = buffer.create(SLOTS * RING * RECORD_BYTES)
	Store.ringHeads = buffer.create(SLOTS)
	Store.ringCounts = buffer.create(SLOTS)
	Store.parts = buffer.create(SLOTS * PART_BYTES)
	Store.holdRecords = buffer.create(SLOTS * RECORD_BYTES)
	Store.holdParts = buffer.create(SLOTS * PART_BYTES)
	Store.rebuilt = buffer.create(CHANGES * RECORD_BYTES)

	Store.started = true
end

--[[
    The newest relay sequence received and the mask of the 16 before it,
    bit 0 for the one just before, which each Move sends back; 0 and 0
    before any block, and again from a spectate's start or end to the next
--]]

function Interpolate.received(): (number, number)
	return Store.acknowledged, Store.mask
end

--[[
    Advances the render time by a frame toward the delay behind the newest
    tick the clock estimates, at the time scale that closes its drift in
    seconds within the scale's range. The delay eases back toward its
    floor, each hide the render time passes closes its stretch, a player's
    that anti-ESP made leaving a frozen body, and so does a withheld slot
    no record has refreshed for a few relay intervals

    @ dt | the frame's seconds, 0 or more
--]]

function Interpolate.frame(dt: number)
	Clock.begun("frame")
	if not (dt >= 0 and dt < math.huge) then
		error(`Interpolate.frame takes the frame's seconds, 0 or more, not {dt}`, 2)
	end

	-- The delay comes back down no faster than the time scale lets the render time catch up
	Store.clock += dt
	Store.delay = math.max(Store.delayBase, Store.delay - (ScaleMax - 1) * dt)

	if not Store.receiving then
		return
	end

	local newest: number = Store.newest + (Store.clock - Store.newestAt) * Store.rate
	local target: number = newest - Store.delay * Store.rate

	if Rendering then
		-- The seconds it would still be off its aim after running at real time this frame
		local drift: number = (target - Store.renderTime) / Store.rate - dt
		local scale: number = math.clamp(1 + drift, ScaleMin, ScaleMax)

		Store.renderTime += dt * Store.rate * scale
	end

	-- Snaps to its aim on the first frame, and once it falls more than delayMax behind the newest tick or passes it
	local behind: number = (newest - Store.renderTime) / Store.rate
	if not Rendering or behind > Store.delayMax or behind < 0 then
		Store.renderTime = target
		Rendering = true
	end

	-- Backward, so a hide taken out swaps in one already passed
	for index: number = #Hiding, 1, -1 do
		local slot: number = Hiding[index]
		local hide: number? = Hides[slot]

		if hide == nil or hide <= Store.renderTime then
			Hiding[index] = Hiding[#Hiding]
			table.remove(Hiding)

			if hide ~= nil then
				-- Only a player's body freezes, and only for a hide anti-ESP made
				local frozen: boolean = Culled[slot] == true and Kinds[slot] == "Player"
				Stretches.close(slot)

				if frozen then
					Frozen[slot] = true
				end

				Stretches.publishHide(slot, frozen)
			end
		end
	end

	-- A withheld character the block stopped carrying has left the target's relevancy
	for slot: number, last: number in Withheld do
		if newest - last > WITHHELD_INTERVALS then
			Stretches.close(slot)
			Stretches.publishHide(slot, false)
		end
	end
end

--[[
    The render time remote characters are drawn at, in relay ticks with
    their fraction, unwrapped from the first block's tick so its whole
    ticks' low 16 bits are the wire's
--]]

function Interpolate.renderTime(): number
	return Store.renderTime
end

--[[
    The delay the render time aims to run behind the newest tick, in
    seconds, which each Move reports
--]]

function Interpolate.delay(): number
	return Store.delay
end

-- Every function a part lists is defined with its signature, and every function a file defines is listed
local _: Types.Own, _: Types.Sample, _: Types.Intake, _: Types.Roster, _: Types.Signals =
	Interpolate, Sample, Intake, Roster, Signals
local _: typeof(Interpolate), _: typeof(Sample), _: typeof(Intake), _: typeof(Roster), _: typeof(Signals) =
	Interpolate :: Types.Own,
	Sample :: Types.Sample,
	Intake :: Types.Intake,
	Roster :: Types.Roster,
	Signals :: Types.Signals

-- Each sibling's functions join the module's table, and a name defined twice stops the load
Merge(Interpolate, { Sample, Intake, Roster, Signals }, "Interpolate")

return Interpolate :: Types.Interpolate
