--[[
    What the relay keeps for each viewer and who watches it: each view, made
    on its first run, a target's watchers enlisted and swept, and the open
    block's recipients on a viewer's turn
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Parent.Constants)
local Pending = require(script.Parent.Pending)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.Turn)

local SLOTS: number = Constants.SLOTS

-- What a viewer's acknowledgment can clear: the blocks it can still name and the pending entries and records they
-- carried
local RING: number = 64
local LOG: number = 8192

-- Each block keeps the recipients still to acknowledge it as a mask, a bit each: SELF its own viewer, and each
-- moderator watching that viewer the bit it was given, 1 to MAX_WATCHERS
-- Whiteoak TODO: the mask is a u32, so one target takes at most 31 watchers; more needs a wider mask per block, two
-- u32s or a buffer of bits a block, once a game puts more than 31 moderators on one target
local SELF: number = 2 ^ 0
local MAX_WATCHERS: number = Constants.MAX_WATCHERS

type Deltas = Types.Deltas
type Key = Types.Key
type View = Types.View
type Withheld = Types.Withheld

local Deltas: Deltas = Store.deltas
local Views: { [Key]: View } = Store.views
local Watched: { View } = Store.watched
local Recipients: { Key } = Store.recipients
local Watchers: { Key } = Store.watchers

local discharge: (view: View, ring: number) -> () = Pending.discharge

local Viewers = {}

-- Takes the stale entries past count off the end of a list a turn refilled, so it is exactly that long
local function trim<T>(list: { T }, count: number)
	local index: number = count + 1
	while list[index] ~= nil do
		list[index] = nil
		index += 1
	end
end
Viewers.trim = trim

-- What the relay keeps for a viewer, made on its first run and kept until it is removed
function Viewers.viewOf(key: Key): View
	local kept: View? = Views[key]
	if kept then
		return kept
	end

	local made: View = {
		key = key,
		distance = Store.radii.leave,
		sequence = Constants.FIRST_SEQUENCE,
		newest = 0,
		turn = 0,
		turned = 0,
		own = nil :: number?,
		tracked = {} :: { number },
		places = buffer.create(SLOTS * 2),
		flags = buffer.create(SLOTS * 2),
		generations = buffer.create(SLOTS),
		kinds = buffer.create(SLOTS),
		visibilityFrom = buffer.create(SLOTS * 2),
		lookFrom = buffer.create(SLOTS * 2),
		heldFrom = buffer.create(SLOTS * 2),
		lookSent = buffer.create(SLOTS * 2),
		heldSent = buffer.create(SLOTS * 2),
		repeats = buffer.create(SLOTS),
		lastRecord = buffer.create(SLOTS * 4),
		shotUntil = buffer.create(SLOTS * 4),
		aim = buffer.create(SLOTS * 4),
		floor = buffer.create(SLOTS * 4),
		baseRuns = buffer.create(Deltas.on and SLOTS * 4 or 0),
		baseFloor = 0,
		ringSequences = buffer.create(RING * 4),
		ringRuns = buffer.create(RING * 4),
		ringStarts = buffer.create(RING * 8),
		ringCounts = buffer.create(RING * 2),
		ringOwed = buffer.create(RING * 4),
		log = buffer.create(LOG * 2),
		logHead = 0,
		watchers = {} :: { [number]: Key },
		bits = {} :: { [Key]: number },
		watcherRuns = buffer.create((MAX_WATCHERS + 1) * 4),
		watcherCount = 0,
		withheld = nil :: Withheld?,
	}
	Views[key] = made

	return made
end

-- A watched target's withheld block state, holding nothing for any slot
local function newWithheld(): Withheld
	return {
		flags = buffer.create(SLOTS),
		lives = buffer.create(SLOTS),
		lookSent = buffer.create(SLOTS * 2),
		heldSent = buffer.create(SLOTS * 2),
		lookFrom = buffer.create(SLOTS * 2),
		heldFrom = buffer.create(SLOTS * 2),
		aim = buffer.create(SLOTS * 4),
	}
end

-- The view of a target that runs a turn of its own this run, which a watcher's copies come from, or nil
function Viewers.targetOf(target: Key): View?
	local view: View? = Views[target]
	if view and view.turn == Store.run then
		return view
	end

	return nil
end

--[[
    Gives a target's new watcher the target's lowest free bit, or nil past
    MAX_WATCHERS, and sends every withheld character's look again for it.
    Its client holds none of the target's records, so they go whole until
    it acknowledges a block from this run on
--]]

function Viewers.enlist(targetView: View, key: Key): number?
	for bit: number = 1, MAX_WATCHERS do
		if targetView.watchers[bit] == nil then
			targetView.watchers[bit] = key
			targetView.bits[key] = bit
			targetView.watcherCount += 1
			targetView.baseFloor = Store.run

			if targetView.watcherCount == 1 then
				table.insert(Watched, targetView)
			end

			local withheld: Withheld? = targetView.withheld
			if withheld then
				buffer.fill(withheld.flags, 0, 0)
			else
				targetView.withheld = newWithheld()
			end

			return bit
		end
	end

	return nil
end

--[[
    Takes a watcher no longer handed in watching its target off the
    target's blocks: each it was still to acknowledge is owed only by the
    rest, and one that none owes any more clears what it carried
--]]

local function unwatch(view: View, bit: number)
	local key: Key = view.watchers[bit]
	view.watchers[bit] = nil
	view.bits[key] = nil
	view.watcherCount -= 1

	local mask: number = 2 ^ bit
	for ring: number = 0, RING - 1 do
		local owed: number = buffer.readu32(view.ringOwed, ring * 4)
		if bit32.btest(owed, mask) then
			owed = bit32.band(owed, bit32.bnot(mask))
			buffer.writeu32(view.ringOwed, ring * 4, owed)

			if owed == 0 then
				discharge(view, ring)
			end
		end
	end
end

-- Unwatches every watcher of a watched view not handed in watching it this run, and a view left with none leaves
function Viewers.sweep(index: number)
	local view: View = Watched[index]
	local run: number = Store.run

	for bit: number = 1, MAX_WATCHERS do
		if view.watchers[bit] ~= nil and buffer.readu32(view.watcherRuns, bit * 4) ~= run then
			unwatch(view, bit)
		end
	end

	if view.watcherCount == 0 then
		Watched[index] = Watched[#Watched]
		Watched[#Watched] = nil
	end
end

-- The open block's recipients on a viewer's turn: the viewer, then each of its watchers by bit
function Viewers.address(view: View)
	Recipients[1] = view.key
	Store.recipientCount = 1
	Store.recipientMask = SELF

	local watchers: number = 0
	if view.watcherCount > 0 then
		for bit: number = 1, MAX_WATCHERS do
			local watcher: Key? = view.watchers[bit]
			if watcher ~= nil then
				Store.recipientCount += 1
				Recipients[Store.recipientCount] = watcher
				Store.recipientMask += 2 ^ bit
				watchers += 1
				Watchers[watchers] = watcher
			end
		end
	end

	trim(Recipients, Store.recipientCount)
	trim(Watchers, watchers)
end

return Viewers
