--[[
    What waits for the slot table to announce its generation: the newest
    reveal or hide, record and look parts of each slot, emptied for a newer
    generation's and never kept for an older one's
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Codec.Block)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Store = require(script.Parent.Store)

local RECORD_BYTES: number = Constants.RECORD_BYTES
local LOOK_REGION: number = Store.LOOK_REGION
local HELD_REGION: number = Store.HELD_REGION
local PART_BYTES: number = Store.PART_BYTES
local GENERATIONS: number = Constants.GENERATIONS -- A generation wraps inside the record's bits beside the slot
local HALF_GENERATIONS: number = Constants.HALF_GENERATIONS

type Kind = Block.Kind
type Look = Block.Look

local HoldGenerations: { [number]: number } = Store.holdGenerations
local HoldKinds: { [number]: Kind } = Store.holdKinds
local HoldVisibilityTicks: { [number]: number } = Store.holdVisibilityTicks
local HoldRecordTicks: { [number]: number } = Store.holdRecordTicks
local HoldLookTicks: { [number]: number } = Store.holdLookTicks
local HoldHeldTicks: { [number]: number } = Store.holdHeldTicks
local HoldLookLengths: { [number]: number } = Store.holdLookLengths
local HoldHeldLengths: { [number]: number } = Store.holdHeldLengths

local Holds = {}

-- The signed difference a - b of two generations, the shorter way round their wrap
local function generationsAhead(a: number, b: number): number
	return (a - b + HALF_GENERATIONS) % GENERATIONS - HALF_GENERATIONS
end

-- Empties a slot's hold of every entry it kept
local function clearHold(slot: number)
	HoldGenerations[slot] = nil
	HoldKinds[slot] = nil
	HoldVisibilityTicks[slot] = nil
	HoldRecordTicks[slot] = nil
	HoldLookTicks[slot] = nil
	HoldHeldTicks[slot] = nil
	HoldLookLengths[slot] = nil
	HoldHeldLengths[slot] = nil
end
Holds.clearHold = clearHold

-- Whether a slot's hold keeps entries of a generation, emptied first for one newer than it holds
function Holds.hold(slot: number, generation: number): boolean
	local held: number? = HoldGenerations[slot]

	if held ~= nil then
		local ahead: number = generationsAhead(generation, held)

		if ahead < 0 then
			return false
		elseif ahead == 0 then
			return true
		end
	end

	clearHold(slot)
	HoldGenerations[slot] = generation

	return true
end

-- Keep the newest visibility entry even when a hide (nil kind) beats the reveal it supersedes to the slot table.
function Holds.visibility(slot: number, kind: Kind?, tick: number)
	local held: number? = HoldVisibilityTicks[slot]

	if held == nil or tick > held then
		HoldKinds[slot] = kind
		HoldVisibilityTicks[slot] = tick
	end
end

-- Keeps a record for a held generation, the newest by its block's tick, its bytes in Store's holdRecords
function Holds.holdRecord(slot: number, tick: number, data: buffer, offset: number)
	local held: number? = HoldRecordTicks[slot]

	if held == nil or tick > held then
		buffer.copy(Store.holdRecords, slot * RECORD_BYTES, data, offset, RECORD_BYTES)
		HoldRecordTicks[slot] = tick
	end
end

-- Keeps the parts a look entry for a held generation carries, their bytes in Store's holdParts
function Holds.holdLook(slot: number, tick: number, look: Look)
	local offset: number = slot * PART_BYTES

	if look.look and tick >= (HoldLookTicks[slot] or -math.huge) then
		buffer.copy(Store.holdParts, offset + LOOK_REGION, look.lookData, look.lookAt, look.lookLength)
		HoldLookLengths[slot] = look.lookLength
		HoldLookTicks[slot] = tick
	end

	if look.held and tick >= (HoldHeldTicks[slot] or -math.huge) then
		buffer.copy(Store.holdParts, offset + HELD_REGION, look.heldData, look.heldAt, look.heldLength)
		HoldHeldLengths[slot] = look.heldLength
		HoldHeldTicks[slot] = tick
	end
end

return Holds
