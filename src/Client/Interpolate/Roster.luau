--[[
    Each slot's life as the client reads it: whether it is withheld, who the
    slot table names in it, a spectate's restart of every stretch, each open
    stretch told again, and the death that ends a life
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Codec.Block)
local Clock = require(script.Parent.Clock)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Holds = require(script.Parent.Holds)
local Looks = require(script.Parent.Looks)
local Reliable = require(script.Parent.Parent.Parent.Codec.Reliable)
local Sequence = require(script.Parent.Parent.Parent.Codec.Sequence)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Stretches = require(script.Parent.Stretches)

local SLOTS: number = Constants.SLOTS
local RING: number = Store.RING
local TICK_BYTES: number = Store.TICK_BYTES
local WIRE: number = Constants.U16_VALUES -- The values a u16 wire tick holds

type Kind = Block.Kind
type Values = State.Values

local Generations: { [number]: number } = Store.generations
local Taken: { [number]: boolean } = Store.taken
local Players: { [number]: Instance } = Store.players
local Kinds: { [number]: Kind } = Store.kinds
local Frozen: { [number]: true } = Store.frozen
local Withheld: { [number]: number } = Store.withheld
local HoldGenerations: { [number]: number } = Store.holdGenerations

local Roster = {}

-- A ring sample's tick, the sample back from the newest at head, base the ring's first
local function tickOf(ticks: buffer, base: number, head: number, back: number): number
	return buffer.readf64(ticks, (base + (head - back) % RING) * TICK_BYTES)
end

--[[
    Whether a slot is drawn only because anti-ESP withheld it from the
    spectated target, as the withheld block carries it
--]]

function Roster.isWithheld(slot: number): boolean
	return Withheld[slot] ~= nil
end

--[[
    Begins a spectate's view, or the moderator's own once it ends, at the
    relay tick the Spectate message names: each slot whose newest record is
    older closes and every frozen body ends, each told to every hide
    callback, a block older than the tick is dropped from then on, as is a
    change record naming a baseline older than it, and the acknowledgment
    starts again from the next block, acknowledging none until it comes

    @ tick | the u16 relay tick the view starts at
--]]

function Roster.restart(tick: number)
	Clock.begun("restart")
	if not (tick >= 0 and tick < WIRE and tick % 1 == 0) then
		error(`Interpolate.restart takes a u16 relay tick, not {tick}`, 2)
	end

	local since: number = tick
	if Store.receiving then
		since = Store.newest + Sequence.difference(tick, Store.newest % WIRE)
	end
	Store.since = since

	for slot: number in Kinds do
		local count: number = buffer.readu8(Store.ringCounts, slot)
		if count == 0 or tickOf(Store.ringTicks, slot * RING, buffer.readu8(Store.ringHeads, slot), 0) < since then
			Stretches.close(slot)
			Stretches.publishHide(slot, false)
		end
	end

	-- A frozen body is the view before's, whichever view left it
	for slot: number in Frozen do
		Frozen[slot] = nil
		Stretches.publishHide(slot, false)
	end

	Store.acking = false
	Store.acknowledged = 0
	Store.mask = 0
end

--[[
    Tells every reveal callback again of each stretch open now, with its
    kind, the slot table's player, its look and its held item, as when it
    opened, for a handle that put its rigs away and draws them again
--]]

function Roster.revealOpen()
	Clock.begun("revealOpen")

	for slot: number, kind: Kind in Kinds do
		Stretches.publishReveal(slot, kind)
	end
end

--[[
    Who the slot table names in a slot, and its look and held item as the
    look entries last gave them, nil for nothing held, for a rig drawn from
    something other than the slot's records, as a spectated target's is
--]]

function Roster.occupant(slot: number): (Instance?, Values, Values?)
	Clock.begun("occupant")
	if not (slot >= 0 and slot < SLOTS and slot % 1 == 0) then
		error(`Interpolate.occupant takes a slot from 0 to {SLOTS - 1}, not {slot}`, 2)
	end

	return Players[slot], Looks.outfitOf(slot), Looks.holding(slot)
end

--[[
    Takes a death message as Volt's Death sends it. The dying life's
    stretch ends with no hide, since the rig drawing it becomes the body's,
    while a frozen body it left is told ended to every hide callback, and
    later entries for that life are ignored. Gives the dying slot, the
    body's slot, the push for the ragdoll, and the dying life's newest
    record's age in seconds by the newest tick the clock estimates, an
    infinite age for a life with none
--]]

function Roster.death(
	character: number,
	body: number,
	pushX: number,
	pushY: number,
	pushZ: number
): (number, number, vector, number)
	Clock.begun("death")

	local slot: number, generation: number, bodySlot: number, _: number, direction: vector =
		Reliable.readDeath(character, body, pushX, pushY, pushZ)

	local age: number = math.huge
	if Generations[slot] == generation then
		if buffer.readu8(Store.ringCounts, slot) > 0 and Store.receiving then
			local newest: number = Store.newest + (Store.clock - Store.newestAt) * Store.rate
			local last: number = tickOf(Store.ringTicks, slot * RING, buffer.readu8(Store.ringHeads, slot), 0)
			age = math.max(newest - last, 0) / Store.rate
		end

		local frozen: boolean = Frozen[slot] ~= nil
		Taken[slot] = false
		Stretches.close(slot)

		-- A frozen body is no drawn slot's rig for the body to take, so it ends as one whose slot was freed does
		if frozen then
			Stretches.publishHide(slot, false)
		end
	end

	if HoldGenerations[slot] == generation then
		Holds.clearHold(slot)
	end

	return slot, bodySlot, direction, age
end

return Roster
