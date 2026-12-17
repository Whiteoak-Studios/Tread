--[[
    What the relay answers of its views: whether a viewer is sent a slot,
    who is, a viewer's view as one keyframe a clip ring starts from, and
    what a slot wears
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Codec.Block)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Keyframe = require(script.Parent.Parent.Parent.Codec.Keyframe)
local Record = require(script.Parent.Parent.Parent.Codec.Record)
local Slots = require(script.Parent.Parent.Slots)
local Store = require(script.Parent.Store)
local Turn = require(script.Parent.Turn)
local Types = require(script.Parent.Parent.Config.Types.Relay)
local Wire = require(script.Parent.Wire)

local RECORD_BYTES: number = Constants.RECORD_BYTES
local MAX_LOOK: number = Constants.MAX_LOOK
local MAX_HELD: number = Constants.MAX_HELD

-- The flags a view's queries read
local SENT: number = Turn.SENT
local OWN: number = Turn.OWN
local WITHHELD: number = Turn.WITHHELD

type Copy = Wire.Copy
type Facts = Types.Facts
type Key = Types.Key
type Keyed = Types.Keyed
type Seen = Types.Seen
type World = Turn.World

local World: World = Turn.world
local Looks: buffer = World.looks
local LookLengths: buffer = World.lookLengths
local LookLives: buffer = World.lookLives
local Helds: buffer = World.helds
local HeldLengths: buffer = World.heldLengths
local Keyed: Keyed = Store.keyed
local Heard: { [Key]: number } = Store.heard
local Watching: { [Key]: Key } = Store.watching
local Homes: { [Key]: number } = Store.homes
local Copies: { [Key]: Copy } = Store.copies
local Revealed: { [Key]: { [number]: number } } = Store.revealed
local Live: Facts = Store.live
local Frozen: Facts = Store.frozen

local Queries = {}

-- The refusal of a value that is no slot for the member named, built only then, or nil for a slot. The member
-- raises it at level 2 itself, which names the line that called the member
local function checkSlot(slot: number, member: string): string?
	if Slots.valid(slot) then
		return nil
	end

	return `Relay.{member} takes one of the slot table's slots, not {slot}`
end

-- A copy of length bytes of source from at, in a buffer of its own
local function slice(source: buffer, at: number, length: number): buffer
	local part: buffer = buffer.create(length)
	buffer.copy(part, 0, source, at, length)

	return part
end

-- Whether a viewer's stretch of a slot belongs to the slot's current life and the viewer is sent it, which a
-- viewer watching a target, its own view set aside, never is
local function sentTo(key: Key, view: Seen, slot: number, generation: number): boolean
	return Watching[key] == nil
		and bit32.btest(buffer.readu16(view.flags, slot * 2), SENT)
		and buffer.readu8(view.generations, slot) == generation
end

-- A key's view by its home: the in-process Turn's own, or the front's copy of a worker's
local function viewAt(key: Key, home: number): Seen?
	if home == 0 then
		return Turn.view(key)
	end

	return Copies[key]
end

-- A key's view, nil before its first
local function viewFor(key: Key): Seen?
	local home: number? = Homes[key]
	if home == nil then
		return nil
	end

	return viewAt(key, home)
end

--[[
    Whether a viewer is currently sent a slot's current life: from the tick
    its reveal was first carried until the tick its hide is, as of the run
    before while a round is out
--]]

function Queries.isSent(key: Key, slot: number): boolean
	local refusal: string? = checkSlot(slot, "isSent")
	if refusal then
		error(refusal, 2)
	end

	local view: Seen? = viewFor(key)
	if not view then
		return false
	end

	local generation: number = Slots.get(slot)

	return sentTo(key, view, slot, generation)
end

--[[
    The viewers currently sent a slot's current life, in a list of their
    own, for a cue the game sends only to the screens that show it, as of
    the run before while a round is out
--]]

function Queries.viewersOf(slot: number): { Key }
	local refusal: string? = checkSlot(slot, "viewersOf")
	if refusal then
		error(refusal, 2)
	end

	local generation: number = Slots.get(slot)
	local keys: { Key } = {}

	for key: Key, home: number in Homes do
		local view: Seen? = viewAt(key, home)
		if view and sentTo(key, view, slot, generation) then
			table.insert(keys, key)
		end
	end

	return keys
end

-- What a slot wears for a keyframe, each in a new buffer: its look when it is set for the life, and its held item
local function worn(slot: number, generation: number, facts: Facts): (buffer, buffer)
	local look: buffer = buffer.create(0)
	if buffer.readu8(LookLives, slot) == generation + 1 then
		look = slice(Looks, slot * MAX_LOOK, buffer.readu8(LookLengths, slot))
	end

	return look, slice(facts.helds, slot * MAX_HELD, buffer.readu8(facts.heldLengths, slot))
end

-- A slot's character for a keyframe: its kind, newest record, look and held item
local function keyed(
	slot: number,
	kind: Block.Kind,
	withheld: boolean,
	generation: number,
	facts: Facts
): Keyframe.Character
	local look: buffer, held: buffer = worn(slot, generation, facts)

	return {
		kind = kind,
		withheld = withheld,
		record = slice(facts.records, slot * RECORD_BYTES, RECORD_BYTES),
		look = look,
		held = held,
	}
end

-- A view's own character for a keyframe, as its last turn claimed it, or nil while it claimed none
local function ownOf(view: Seen, facts: Facts): Keyframe.Own?
	local slot: number? = view.own
	if slot == nil or not bit32.btest(buffer.readu16(view.flags, slot * 2), OWN) then
		return nil
	end

	local generation: number = buffer.readu8(view.generations, slot)
	local look: buffer, held: buffer = worn(slot, generation, facts)

	return { id = Record.id(slot, generation), look = look, held = held }
end

--[[
    A viewer's current view as one buffer a clip ring starts from: each
    character its client is sent with its kind, newest record, look and
    held item, the called platforms the server handle passes in, the
    gravity in force, the shared table's when none is given, and its own
    character with its look and held item. A moderator watching a target is
    sent the target's view, so its keyframe holds the target's characters,
    its own character and, marked withheld, those withheld from the target,
    with their looks. While a round is out, a worker's view is as of the run
    before
--]]

function Queries.keyframe(key: Key, platforms: { Keyframe.Platform }?, gravity: number?): buffer
	local characters: { Keyframe.Character } = {}
	local view: Seen? = viewFor(key)
	local sequence: number = 0
	local own: Keyframe.Own? = nil

	local facts: Facts = Live
	if Store.out then
		facts = Frozen
	end

	if view then
		sequence = Heard[key] or 0

		local source: Seen = view
		local sourceKey: Key = key
		local watching: Key? = Watching[key]
		if watching ~= nil then
			local watched: Seen? = viewFor(watching)
			if watched then
				source = watched
				sourceKey = watching
			end
		end

		-- An in-process view took this run's turn at the dispatch, so it goes with the world this run left
		if Store.out and Homes[sourceKey] == 0 then
			facts = Live
		end

		own = ownOf(source, facts)

		local revealed: { [number]: number }? = Revealed[sourceKey]
		for _, slot: number in source.tracked do
			if bit32.btest(buffer.readu16(source.flags, slot * 2), SENT) then
				local code: number = buffer.readu8(source.kinds, slot)
				local given: number? = revealed and revealed[slot]
				if given ~= nil then
					code = given
				end

				local kind: Block.Kind = Block.KINDS[code + 1]
				table.insert(characters, keyed(slot, kind, false, buffer.readu8(source.generations, slot), facts))
			end
		end

		-- The withheld set as the target's last turn left it, players alone
		local withheld: { read flags: buffer, read lives: buffer }? = source.withheld
		if source ~= view and withheld then
			for _, slot: number in source.tracked do
				local life: number = buffer.readu8(withheld.lives, slot)
				if
					bit32.btest(buffer.readu8(withheld.flags, slot), WITHHELD)
					and life == buffer.readu8(facts.generations, slot)
				then
					table.insert(characters, keyed(slot, "Player", true, life, facts))
				end
			end
		end
	end

	return Keyframe.write({
		hash = Keyed.hash,
		tick = facts.tick,
		sequence = sequence,
		characters = characters,
		platforms = platforms or {},
		gravity = gravity or Keyed.gravity,
		own = own,
	})
end

--[[
    What a slot wears, each in a new buffer: its look for its current life,
    empty while none is set, and its held item as the last relay run packed
    it, empty while nothing is held
--]]

function Queries.wearing(slot: number): (buffer, buffer)
	local refusal: string? = checkSlot(slot, "wearing")
	if refusal then
		error(refusal, 2)
	end

	local generation: number = Slots.get(slot)
	local look: number = 0
	if buffer.readu8(LookLives, slot) == generation + 1 then
		look = buffer.readu8(LookLengths, slot)
	end

	return slice(Looks, slot * MAX_LOOK, look), slice(Helds, slot * MAX_HELD, buffer.readu8(HeldLengths, slot))
end

return Queries
