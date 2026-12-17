--[[
    The crowd cap: a heap of a viewer's nearest candidates, kept across
    turns, and the members it picks once the viewer has more candidates
    than tiers.crowd.size, each stamped with its capping turn
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Parent.Constants)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.Turn)

local SLOTS: number = Constants.SLOTS

-- What a viewer holds for a slot, a bit each
local SENT: number = 2 ^ 3 -- Currently sent: from the tick its reveal is first carried until its hide is
local REVEAL: number = 2 ^ 4 -- A reveal pending
local HIDE: number = 2 ^ 5 -- A hide pending
local OUTSIDE: number = 2 ^ 12 -- Held to the out-of-view rate on its last run, so it is owed a record once it isn't

type View = Types.View
type World = Types.World

local KIND_CODES: { [string]: number } = Store.KIND_CODES
local PLAYER: number = KIND_CODES.Player

local World: World = Store.world
local Present: buffer = World.present
local Kinds: buffer = World.kinds

-- The crowd cap's selection, kept across turns: a heap of the nearest candidates so far, its farthest at place 0, the
-- capping turn each slot was last a member on, and since start the turns that capped and the candidates they held out
local Crowd = {
	keys = buffer.create(SLOTS * 8), -- f64 by heap place: the candidate's key
	slots = buffer.create(SLOTS * 2), -- u16 by heap place: its slot
	members = buffer.create(SLOTS * 8), -- f64 by slot
	turns = 0,
	rest = 0,
}

--[[
    Picks a viewer's crowd cap members once it has more candidates than
    tiers.crowd.size, the players it is sent this run with no reveal or hide
    pending: that many with the smallest key, ties to the lower slot, each
    the squared distance over the square of the pair's weight, a recent
    shooter's times the cone's unless its last run held it out of view.
    Gives whether the turn caps, its members stamped with the turn
--]]

function Crowd.cap(view: View, origin: vector): boolean
	local size: number = Store.tune.crowdSize
	local tracked: { number } = view.tracked
	local viewFlags: buffer = view.flags
	local run: number = Store.run
	local count: number = 0

	for _, slot: number in tracked do
		if
			bit32.band(buffer.readu16(viewFlags, slot * 2), SENT + REVEAL + HIDE) == SENT
			and buffer.readu32(Present, slot * 4) == run
			and buffer.readu8(Kinds, slot) == PLAYER
		then
			count += 1
		end
	end

	if count <= size then
		return false
	end

	local keys: buffer = Crowd.keys
	local slots: buffer = Crowd.slots
	local positions: { vector } = Store.radii.grid.positions
	local shotUntil: buffer = view.shotUntil
	local runTick: number = Store.runTick
	local weightShooter: number = Store.weightShooter
	local weightCone: number = Store.weightCone
	local held: number = 0

	for _, slot: number in tracked do
		local flags: number = buffer.readu16(viewFlags, slot * 2)
		if
			bit32.band(flags, SENT + REVEAL + HIDE) ~= SENT
			or buffer.readu32(Present, slot * 4) ~= run
			or buffer.readu8(Kinds, slot) ~= PLAYER
		then
			continue
		end

		local weight: number = 1
		if buffer.readu32(shotUntil, slot * 4) >= runTick then
			weight = weightShooter
		end

		if not bit32.btest(flags, OUTSIDE) then
			weight *= weightCone
		end

		local offset: vector = positions[slot + 1] - origin
		local key: number = vector.dot(offset, offset) / (weight * weight)
		local place: number = held

		if held < size then
			-- Up from the end of the heap, past each parent nearer than it
			held += 1

			while place > 0 do
				local parent: number = (place - 1) // 2
				local parentKey: number = buffer.readf64(keys, parent * 8)
				local parentSlot: number = buffer.readu16(slots, parent * 2)
				if parentKey > key or (parentKey == key and parentSlot > slot) then
					break
				end

				buffer.writef64(keys, place * 8, parentKey)
				buffer.writeu16(slots, place * 2, parentSlot)
				place = parent
			end
		else
			-- Nearer than the farthest member, it takes that one's place and goes down past each child farther than it
			local rootKey: number = buffer.readf64(keys, 0)
			if key > rootKey or (key == rootKey and slot > buffer.readu16(slots, 0)) then
				continue
			end

			place = 0
			while place * 2 + 1 < size do
				local child: number = place * 2 + 1
				local childKey: number = buffer.readf64(keys, child * 8)
				local childSlot: number = buffer.readu16(slots, child * 2)
				local right: number = child + 1
				if right < size then
					local rightKey: number = buffer.readf64(keys, right * 8)
					local rightSlot: number = buffer.readu16(slots, right * 2)
					if rightKey > childKey or (rightKey == childKey and rightSlot > childSlot) then
						child, childKey, childSlot = right, rightKey, rightSlot
					end
				end

				if childKey < key or (childKey == key and childSlot < slot) then
					break
				end

				buffer.writef64(keys, place * 8, childKey)
				buffer.writeu16(slots, place * 2, childSlot)
				place = child
			end
		end

		buffer.writef64(keys, place * 8, key)
		buffer.writeu16(slots, place * 2, slot)
	end

	local turn: number = Crowd.turns + 1
	local members: buffer = Crowd.members
	Crowd.turns = turn
	Crowd.rest += count - size

	for place: number = 0, size - 1 do
		buffer.writef64(members, buffer.readu16(slots, place * 2) * 8, turn)
	end

	return true
end

return Crowd
