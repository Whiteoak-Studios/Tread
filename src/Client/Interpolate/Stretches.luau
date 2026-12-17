--[[
    Each slot's stretch of being sent to this viewer: a reveal or a hide as
    it applies, a stretch's end, a slot's life as the slot table announces
    it, and the reveal and hide callbacks each is told to
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Codec.Block)
local Looks = require(script.Parent.Looks)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.Interpolate)

type HideCallback = Types.HideCallback
type Kind = Block.Kind
type RevealCallback = Types.RevealCallback
type Values = State.Values

local Generations: { [number]: number } = Store.generations
local Taken: { [number]: boolean } = Store.taken
local Players: { [number]: Instance } = Store.players
local Kinds: { [number]: Kind } = Store.kinds
local Changed: { [number]: number } = Store.changed
local Hides: { [number]: number } = Store.hides
local Culled: { [number]: boolean } = Store.culled
local Frozen: { [number]: true } = Store.frozen
local Hiding: { number } = Store.hiding
local Withheld: { [number]: number } = Store.withheld
local Places: { [number]: vector } = Store.places
local PlaceYaws: { [number]: number } = Store.placeYaws
local FallTicks: { [number]: number } = Store.fallTicks
local LookLengths: { [number]: number } = Store.lookLengths
local HeldLengths: { [number]: number } = Store.heldLengths
local LookTicks: { [number]: number } = Store.lookTicks
local HeldTicks: { [number]: number } = Store.heldTicks
local RevealListeners: { [{ nil }]: RevealCallback } = Store.revealListeners
local HideListeners: { [{ nil }]: HideCallback } = Store.hideListeners

local Stretches = {}

-- Forgets where a sleeper lay and the fall it was drawn along, so its next record lies where it puts it
local function forgetPlace(slot: number)
	Places[slot] = nil
	PlaceYaws[slot] = nil
	FallTicks[slot] = nil
end
Stretches.forgetPlace = forgetPlace

-- Tells every reveal callback of a stretch opened or a kind changed, with the slot's player, look and held item
local function publishReveal(slot: number, kind: Kind)
	local player: Instance? = Players[slot]
	local outfit: Values = Looks.outfitOf(slot)
	local held: Values? = Looks.holding(slot)

	for _, callback: RevealCallback in RevealListeners do
		callback(slot, kind, player, outfit, held)
	end
end
Stretches.publishReveal = publishReveal

--[[
    Applies a reveal: a newer one than the life's last reveal or hide opens
    a stretch with an empty ring, marks a change of kind, takes back a hide
    still waiting or ends a withholding, since the target is sent the slot
    again, and an older one is a repeat from before it. A frozen body the
    stretch before left is the new stretch's from here on
--]]

function Stretches.reveal(slot: number, kind: Kind, tick: number)
	local last: number? = Changed[slot]
	if last ~= nil and tick <= last then
		return
	end

	Changed[slot] = tick
	Hides[slot] = nil
	Culled[slot] = nil
	Frozen[slot] = nil
	Withheld[slot] = nil

	local open: Kind? = Kinds[slot]
	if open == kind then
		return
	elseif open == nil then
		buffer.writeu8(Store.ringCounts, slot, 0)
	end

	Kinds[slot] = kind
	forgetPlace(slot)
	publishReveal(slot, kind)
end

-- Tells every hide callback of a stretch ended, and whether it left a frozen body, or of a frozen body ended
local function publishHide(slot: number, frozen: boolean)
	for _, callback: HideCallback in HideListeners do
		callback(slot, frozen)
	end
end
Stretches.publishHide = publishHide

--[[
    A hide newer than the life's last reveal or hide waits for the render
    time to pass its tick. Each copy of a pending hide carries its own
    run's reason, so the newest copy's stands, for the hide while it waits
    and for the frozen body it left, which a copy anti-ESP didn't make
    ends. One no newer than a withheld record of the slot changes nothing,
    since a spectating moderator still draws it

    @ culled | whether anti-ESP made the hide, in the run this copy was written
--]]

function Stretches.hideAt(slot: number, tick: number, culled: boolean)
	local last: number? = Changed[slot]
	if last ~= nil and tick <= last then
		return
	end

	Changed[slot] = tick

	if Kinds[slot] == nil then
		if Frozen[slot] and not culled then
			Frozen[slot] = nil
			publishHide(slot, false)
		end

		return
	end

	Culled[slot] = culled

	if Hides[slot] ~= nil then
		return
	end

	Hides[slot] = tick

	if not table.find(Hiding, slot) then
		table.insert(Hiding, slot)
	end
end

-- Ends a slot's stretch, its withholding, its fall and any frozen body, and empties its ring
local function close(slot: number)
	Kinds[slot] = nil
	Hides[slot] = nil
	Culled[slot] = nil
	Frozen[slot] = nil
	Withheld[slot] = nil
	forgetPlace(slot)
	buffer.writeu8(Store.ringCounts, slot, 0)
end
Stretches.close = close

--[[
    Announces a slot's life: a freed slot or a new generation ends the
    life drawn now, or the frozen body it left, told to every hide
    callback, and a new generation starts with no reveal, hide or look of
    its own
--]]

function Stretches.announce(slot: number, generation: number, taken: boolean, player: Instance?)
	local renewed: boolean = Generations[slot] ~= generation

	if (Kinds[slot] ~= nil or Frozen[slot]) and (renewed or not taken) then
		close(slot)
		publishHide(slot, false)
	end

	if renewed then
		Changed[slot] = nil
		LookLengths[slot] = nil
		HeldLengths[slot] = nil
		LookTicks[slot] = nil
		HeldTicks[slot] = nil
	end

	Generations[slot] = generation
	Taken[slot] = taken
	Players[slot] = player
end

return Stretches
