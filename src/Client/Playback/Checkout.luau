--[[
    A clip's rigs out of the client's pool: one checked out for each slot's
    life, dressed and holding as its newest parts say, drawn under the
    spectate outline or out of it, and given back
--]]

--!strict
--!native
local Checkout = {}

local Block = require(script.Parent.Parent.Parent.Codec.Block)
local PlaybackTypes = require(script.Parent.Parent.Config.Types.Playback)
local RigsTypes = require(script.Parent.Parent.Config.Types.Rigs)
local State = require(script.Parent.Parent.Parent.Step.State)
local Types = require(script.Parent.Parent.Parent.Types)

type Drawn = PlaybackTypes.Drawn
type Kind = Block.Kind
type Part = PlaybackTypes.Part
type Self = PlaybackTypes.Playback
type Slot = Types.Slot
type Track = PlaybackTypes.Track
type Values = State.Values

-- Runs where one of the game's rig hooks raised an error, so its warning keeps the hook's stack
local function warnHook(message: unknown)
	local stack: string = debug.traceback(tostring(message), 2)
	warn(`A rig hook threw for a clip's rig, and the playback carried on without it: {stack}`)
end

-- The last index of an ascending list whose value is at or before a value, 0 for none, beside the checkout that
-- runs it for every drawn slot, since Luau copies a small function only into a caller in its own file
local function latest(values: { number }, value: number): number
	local low: number = 1
	local high: number = #values
	local found: number = 0

	while low <= high do
		local middle: number = (low + high) // 2

		if values[middle] <= value then
			found = middle
			low = middle + 1
		else
			high = middle - 1
		end
	end

	return found
end

-- A life's newest part at a clip tick, nil when the newest one by then is an older life's or there is none
local function partAt(parts: { Part }, ticks: { number }, generation: number, clip: number): Part?
	local part: Part? = parts[latest(ticks, clip)]
	if part == nil or part.generation ~= generation then
		return nil
	end

	return part
end

--[[
    Keeps a clip rig out for a slot's life at a clip tick: one checked out
    from the pool, dressed and holding as that life's newest parts by then
    say, a rig of another life given back first, and its slot's kind and
    withholding as they stand. Nil when the dress hook threw, so the next
    render tries again
--]]

function Checkout._out(
	self: Self,
	slot: number,
	generation: number,
	kind: Kind,
	withheld: boolean,
	clip: number
): Drawn?
	local rigs: RigsTypes.Rigs = self._rigs
	local track: Track? = self._tracked[slot]
	local look: Part? = nil
	local held: Part? = nil
	if track then
		look = partAt(track.looks, track.lookTicks, generation, clip)
		held = partAt(track.helds, track.heldTicks, generation, clip)
	end

	local kept: Drawn? = self._drawn[slot]
	if kept and kept.generation ~= generation then
		self:_release(slot, kept)
		kept = nil
	end

	if kept == nil then
		local outfit: Values = look and look.values or {}
		local checked: boolean, rig: Model? = xpcall(rigs.checkout, warnHook, rigs, slot, outfit, false)
		if not checked or not rig then
			return nil
		end

		local values: Values? = held and held.values
		if values then
			xpcall(rigs.hold, warnHook, rigs, slot, values)
		end

		local entry: Slot = { id = slot, kind = kind, player = nil, withheld = withheld }
		local made: Drawn = {
			slot = entry,
			generation = generation,
			look = look,
			held = held,
			shown = false,
			outlined = false,
			state = State.new(),
			seen = self._renders,
		}

		self._drawn[slot] = made
		self._settings.spawned(entry, rig)

		return made
	end

	local drawn: Drawn = kept
	drawn.seen = self._renders
	drawn.slot.kind = kind
	drawn.slot.withheld = withheld

	if look ~= drawn.look then
		drawn.look = look
		xpcall(rigs.dress, warnHook, rigs, slot, look and look.values or {})
	end

	if held ~= drawn.held then
		drawn.held = held
		xpcall(rigs.hold, warnHook, rigs, slot, held and held.values)
	end

	return drawn
end

-- Draws a clip rig under the spectate outline or out of it, telling the pool only of a change
function Checkout._outline(self: Self, slot: number, drawn: Drawn, outlined: boolean)
	if drawn.outlined == outlined then
		return
	end

	drawn.outlined = outlined
	xpcall(self._rigs.outline, warnHook, self._rigs, slot, outlined)
end

-- Gives a clip rig back to the pool and tells the despawn
function Checkout._release(self: Self, slot: number, drawn: Drawn)
	self._drawn[slot] = nil
	if self._watched == slot then
		self._watched = nil
	end

	xpcall(self._rigs.release, warnHook, self._rigs, slot)
	self._settings.despawned(drawn.slot)
end

-- The slot a clip rig is drawn for, the same table from its spawn to its despawn, nil for a slot with none
function Checkout.slotOf(self: Self, slot: number): Slot?
	local drawn: Drawn? = self._drawn[slot]
	if drawn == nil then
		return nil
	end

	return drawn.slot
end

return Checkout
