--[[
    Each slot's look entry parts as last applied: the look and the held item
    kept, unpacked against the game's declarations and told to the dress and
    hold callbacks only when their bytes change
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Codec.Block)
local Fields = require(script.Parent.Parent.Parent.Codec.Fields)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.Interpolate)

local LOOK_REGION: number = Store.LOOK_REGION
local HELD_REGION: number = Store.HELD_REGION
local PART_BYTES: number = Store.PART_BYTES

type DressCallback = Types.DressCallback
type HoldCallback = Types.HoldCallback
type Layout = Fields.Layout
type Look = Block.Look
type Values = State.Values

local LookLengths: { [number]: number } = Store.lookLengths
local HeldLengths: { [number]: number } = Store.heldLengths
local LookTicks: { [number]: number } = Store.lookTicks
local HeldTicks: { [number]: number } = Store.heldTicks
local DressListeners: { [{ nil }]: DressCallback } = Store.dressListeners
local HoldListeners: { [{ nil }]: HoldCallback } = Store.holdListeners

-- Each slot's look and held item as the look entries last gave them, a table each slot keeps and refills
local Outfits: { [number]: Values } = {}
local Helds: { [number]: Values } = {}

local Looks = {}

-- A slot's look values, made at its first look and reused
local function outfitOf(slot: number): Values
	local outfit: Values? = Outfits[slot]

	if outfit == nil then
		outfit = {}
		Outfits[slot] = outfit
	end

	return outfit :: Values
end
Looks.outfitOf = outfitOf

-- A slot's held item values, made at its first held item and reused
local function heldOf(slot: number): Values
	local held: Values? = Helds[slot]

	if held == nil then
		held = {}
		Helds[slot] = held
	end

	return held :: Values
end

-- What a slot holds now, nil for nothing
local function holding(slot: number): Values?
	local length: number? = HeldLengths[slot]

	if length == nil or length == 0 then
		return nil
	end

	return heldOf(slot)
end
Looks.holding = holding

-- Whether packed bytes differ from those a slot's part last applied at offset of Store's parts
local function differs(previous: number?, offset: number, data: buffer, at: number, length: number): boolean
	if previous ~= length then
		return true
	end

	local parts: buffer = Store.parts
	for index: number = 0, length - 1 do
		if buffer.readu8(parts, offset + index) ~= buffer.readu8(data, at + index) then
			return true
		end
	end

	return false
end

--[[
    Keeps a look entry's part as a slot's in Store's parts and says whether
    it changed. A block older than the one the part last came in, or the
    same bytes again, as each pending entry repeats until acknowledged,
    changes nothing
--]]

local function keep(
	slot: number,
	region: number,
	tick: number,
	data: buffer,
	at: number,
	length: number,
	lengths: { [number]: number },
	ticks: { [number]: number }
): boolean
	local last: number? = ticks[slot]
	if last ~= nil and tick < last then
		return false
	end

	ticks[slot] = tick

	local offset: number = slot * PART_BYTES + region
	if not differs(lengths[slot], offset, data, at, length) then
		return false
	end

	buffer.copy(Store.parts, offset, data, at, length)
	lengths[slot] = length

	return true
end

-- Unpacks a kept part into a slot's values, erroring on one its declarations refuse
local function unpackPart(list: Fields.List, offset: number, length: number, into: Values)
	local failed: number? = Fields.read(list, Store.parts, offset, length, into)
	if failed then
		error(`A look entry's {list.name} part fails its declarations at field {failed}`)
	end
end

-- The game's compiled declarations, erroring before start
local function declared(): Layout
	local layout: Layout? = Store.declared
	if not layout then
		error("Interpolate unpacked a look before Interpolate.start")
	end

	return layout
end

-- Applies a look part, its new values told to every dress callback
local function dressLook(slot: number, tick: number, data: buffer, at: number, length: number)
	if not keep(slot, LOOK_REGION, tick, data, at, length, LookLengths, LookTicks) then
		return
	end

	local outfit: Values = outfitOf(slot)
	unpackPart(declared().slot, slot * PART_BYTES + LOOK_REGION, length, outfit)

	for _, callback: DressCallback in DressListeners do
		callback(slot, outfit)
	end
end
Looks.dressLook = dressLook

-- Applies a held part, one of length 0 holding nothing, told to every hold callback
local function dressHeld(slot: number, tick: number, data: buffer, at: number, length: number)
	if not keep(slot, HELD_REGION, tick, data, at, length, HeldLengths, HeldTicks) then
		return
	end

	if length > 0 then
		unpackPart(declared().held, slot * PART_BYTES + HELD_REGION, length, heldOf(slot))
	end

	local held: Values? = holding(slot)
	for _, callback: HoldCallback in HoldListeners do
		callback(slot, held)
	end
end
Looks.dressHeld = dressHeld

-- Applies a look entry's parts, each present one told when it changed
function Looks.dress(slot: number, tick: number, look: Look)
	if look.look then
		dressLook(slot, tick, look.lookData, look.lookAt, look.lookLength)
	end

	if look.held then
		dressHeld(slot, tick, look.heldData, look.heldAt, look.heldLength)
	end
end

return Looks
