--[[
    What the relay, the withheld blocks and the slot table hand in: each
    block's hides, looks, reveals, records and footsteps, and each slot
    table entry with what its slot held, every record into its slot's ring
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Codec.Block)
local Changes = require(script.Parent.Changes)
local Clock = require(script.Parent.Clock)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Falls = require(script.Parent.Falls)
local Holds = require(script.Parent.Holds)
local Looks = require(script.Parent.Looks)
local Record = require(script.Parent.Parent.Parent.Codec.Record)
local Reliable = require(script.Parent.Parent.Parent.Codec.Reliable)
local Store = require(script.Parent.Store)
local Stretches = require(script.Parent.Stretches)
local Types = require(script.Parent.Parent.Config.Types.Interpolate)

local RECORD_BYTES: number = Constants.RECORD_BYTES
local PAST_BYTES: number = Constants.PAST_BYTES -- A reveal's past record, its age before its whole record
local RING: number = Store.RING
local TICK_BYTES: number = Store.TICK_BYTES
local GENERATIONS: number = Constants.GENERATIONS -- A generation wraps inside the record's bits beside the slot
local HALF_GENERATIONS: number = Constants.HALF_GENERATIONS

type Entry = Reliable.Entry
type Footstep = Block.Footstep
type FootstepCallback = Types.FootstepCallback
type Hide = Block.Hide
type Kind = Block.Kind
type Look = Block.Look

-- What an entry naming a slot and generation meets in the slot table: it applies, it waits for the table's entry,
-- or its life is over
type Verdict = "Apply" | "Hold" | "Ignore"

local Generations: { [number]: number } = Store.generations
local Taken: { [number]: boolean } = Store.taken
local Kinds: { [number]: Kind } = Store.kinds
local Changed: { [number]: number } = Store.changed
local Hides: { [number]: number } = Store.hides
local Culled: { [number]: boolean } = Store.culled
local Frozen: { [number]: true } = Store.frozen
local Withheld: { [number]: number } = Store.withheld
local FootstepListeners: { [{ nil }]: FootstepCallback } = Store.footstepListeners
local Read: Block.Block = Store.read
local Step: Footstep = { at = vector.zero, kind = "Walk", material = Enum.Material.Air } -- Each entry's, refilled

local Intake = {}

-- The signed difference a - b of two generations, the shorter way round their wrap
local function generationsAhead(a: number, b: number): number
	return (a - b + HALF_GENERATIONS) % GENERATIONS - HALF_GENERATIONS
end

--[[
    What the slot table makes of an entry naming a slot and generation: an
    unannounced slot's or a newer generation's waits, an older generation's
    is ignored, as is the announced one's once the slot is freed or its
    life has died
--]]

local function judge(slot: number, generation: number): Verdict
	local announced: number? = Generations[slot]
	if announced == nil then
		return "Hold"
	end

	local ahead: number = generationsAhead(generation, announced)

	if ahead > 0 then
		return "Hold"
	elseif ahead < 0 or not Taken[slot] then
		return "Ignore"
	end

	return "Apply"
end

--[[
    Adds a record to an open stretch's ring as its newest sample. One no
    newer than the ring's newest, or past a hide still waiting, is dropped,
    and a sleeper's is checked for a move
--]]

local function push(slot: number, tick: number, data: buffer, offset: number)
	if Kinds[slot] == nil then
		return
	end

	local hide: number? = Hides[slot]
	if hide ~= nil and tick > hide then
		return
	end

	local base: number = slot * RING
	local count: number = buffer.readu8(Store.ringCounts, slot)
	local head: number = buffer.readu8(Store.ringHeads, slot)

	if count > 0 then
		if tick <= buffer.readf64(Store.ringTicks, (base + head) * TICK_BYTES) then
			return
		end

		head = (head + 1) % RING
	else
		head = 0
	end

	buffer.writef64(Store.ringTicks, (base + head) * TICK_BYTES, tick)
	buffer.copy(Store.ringRecords, (base + head) * RECORD_BYTES, data, offset, RECORD_BYTES)
	buffer.writeu8(Store.ringHeads, slot, head)
	buffer.writeu8(Store.ringCounts, slot, math.min(count + 1, RING))

	if Kinds[slot] == "Sleeper" then
		Falls.move(slot, tick, data, offset)
	end
end

--[[
    Draws a record a withheld block carries. One older than the slot's
    newest reveal or hide is a straggler; any other opens a stretch for a
    slot not drawn, with no reveal of its own, takes back a hide still
    waiting, and keeps the slot withheld until a reveal or until its
    records stop
--]]

local function withhold(slot: number, tick: number, data: buffer, offset: number)
	local last: number? = Changed[slot]
	if last ~= nil and tick < last then
		return
	end

	Changed[slot] = tick
	Hides[slot] = nil
	Culled[slot] = nil
	Frozen[slot] = nil

	local newest: number? = Withheld[slot]
	if newest == nil or tick > newest then
		Withheld[slot] = tick
	end

	if Kinds[slot] == nil then
		Kinds[slot] = "Player"
		buffer.writeu8(Store.ringCounts, slot, 0)
		Stretches.forgetPlace(slot)
		Stretches.publishReveal(slot, "Player")
	end

	push(slot, tick, data, offset)
end

-- Applies a block's look entries, holding those for a generation the slot table hasn't announced
local function applyLooks(tick: number)
	for index: number = 1, Read.lookCount do
		local look: Look = Read.looks[index]
		local verdict: Verdict = judge(look.slot, look.generation)

		if verdict == "Apply" then
			Looks.dress(look.slot, tick, look)
		elseif verdict == "Hold" and Holds.hold(look.slot, look.generation) then
			Holds.holdLook(look.slot, tick, look)
		end
	end
end

-- Applies one record of a block, holding one for a generation the slot table hasn't announced
local function applyRecord(tick: number, data: buffer, offset: number)
	local slot: number, generation: number = Record.split(buffer.readu16(data, offset))
	local verdict: Verdict = judge(slot, generation)

	if verdict == "Apply" then
		push(slot, tick, data, offset)
	elseif verdict == "Hold" and Holds.hold(slot, generation) then
		Holds.holdRecord(slot, tick, data, offset)
	end
end

--[[
    Reads one relay block: moves the newest tick and the delay, rebuilds
    its change records as whole records, acknowledges its sequence unless
    one of them couldn't be, then applies its hides, looks, reveals,
    records and footstep entries in that order, so a reveal carries the
    look its block brought. A reveal's past records go into the slot's ring
    behind it, at their own ticks and never as baselines. An entry for a
    generation the slot table hasn't announced waits for it, a reveal's
    past dropped, and one for an older generation is dropped, as is a
    block older than the newest spectate start or end. It errors on a
    block that isn't one
--]]

function Intake.receive(data: buffer)
	Clock.begun("receive")
	Block.read(data, Read)
	if Clock.stale(Read.tick) then
		return
	end

	local tick: number = Clock.arrive(Read.tick)
	local rebuilt: number, complete: boolean = Changes.rebuild(tick)

	-- A block holding a change it couldn't rebuild goes unacknowledged, so the server falls back to an older baseline
	if complete then
		Clock.acknowledge(Read.sequence)
	end

	for index: number = 1, Read.hideCount do
		local hide: Hide = Read.hides[index]
		local verdict: Verdict = judge(hide.slot, hide.generation)

		if verdict == "Apply" then
			Stretches.hideAt(hide.slot, tick, hide.culled)
		elseif verdict == "Hold" and Holds.hold(hide.slot, hide.generation) then
			Holds.visibility(hide.slot, nil, tick)
		end
	end

	applyLooks(tick)

	for index: number = 1, Read.revealCount do
		local entry: Block.Reveal = Read.reveals[index]
		local verdict: Verdict = judge(entry.slot, entry.generation)

		if verdict == "Apply" then
			Stretches.reveal(entry.slot, entry.kind, tick)

			-- Its past goes in oldest first, ahead of the block's own record, so the slot draws on the frame it arrives
			local past: buffer? = Read.pastData
			local count: number? = entry.pastCount
			local at: number? = entry.pastAt
			if past and count and at then
				for back: number = 0, count - 1 do
					local offset: number = at + back * PAST_BYTES
					push(entry.slot, tick - buffer.readu8(past, offset), past, offset + 1)
				end
			end
		elseif verdict == "Hold" and Holds.hold(entry.slot, entry.generation) then
			Holds.visibility(entry.slot, entry.kind, tick)
		end
	end

	local records: buffer = Read.recordData
	for index: number = 1, Read.recordCount do
		applyRecord(tick, records, Read.records[index])
	end

	-- Each rebuilt change as a whole record of the block
	local whole: buffer = Store.rebuilt
	for index: number = 0, rebuilt - 1 do
		applyRecord(tick, whole, index * RECORD_BYTES)
	end

	-- A footstep entry names no player, so every one goes on as it comes
	for index: number = 1, Read.footstepCount do
		Block.readFootstep(Read.footstepData, Read.footsteps[index], Step)

		for _, callback: FootstepCallback in FootstepListeners do
			callback(Step)
		end
	end
end

--[[
    Reads one withheld block, which a spectating moderator gets beside the
    target's copy: its look entries as a relay block's, and each record of
    a live player anti-ESP withheld from the target, which opens that slot
    with no reveal and keeps it withheld while its records keep coming. It
    never moves the acknowledgment, and errors on a block that isn't one
    or holds a change record, since a withheld block's records go whole
--]]

function Intake.withheld(data: buffer)
	Clock.begun("withheld")
	Block.read(data, Read)
	if Read.revealCount ~= 0 or Read.hideCount ~= 0 or Read.footstepCount ~= 0 then
		error("A withheld block carries no reveal, hide or footstep entries", 2)
	elseif Read.changeCount ~= 0 then
		error("A withheld block carries its records whole, never as change records", 2)
	elseif Clock.stale(Read.tick) then
		return
	end

	local tick: number = Clock.arrive(Read.tick)
	applyLooks(tick)

	-- A record for a generation the slot table hasn't announced is dropped, since the next comes at its band's rate
	local records: buffer = Read.recordData
	for index: number = 1, Read.recordCount do
		local offset: number = Read.records[index]
		local slot: number, generation: number = Record.split(buffer.readu16(records, offset))

		if judge(slot, generation) == "Apply" then
			withhold(slot, tick, records, offset)
		end
	end
end

-- Applies what a slot's hold kept once the table announces its generation, or drops it for a life already over
local function release(slot: number)
	local generation: number? = Store.holdGenerations[slot]
	if generation == nil then
		return
	end

	local verdict: Verdict = judge(slot, generation)
	if verdict == "Hold" then
		return
	end

	if verdict == "Apply" then
		-- A spectate switch may have crossed this hold. Keep only entries from the current view.
		local since: number = Store.since or -math.huge
		local offset: number = slot * Store.PART_BYTES
		local lookTick: number? = Store.holdLookTicks[slot]
		local heldTick: number? = Store.holdHeldTicks[slot]
		local lookLength: number? = Store.holdLookLengths[slot]
		local heldLength: number? = Store.holdHeldLengths[slot]

		if lookTick ~= nil and lookTick >= since and lookLength ~= nil then
			Looks.dressLook(slot, lookTick, Store.holdParts, offset + Store.LOOK_REGION, lookLength)
		end

		if heldTick ~= nil and heldTick >= since and heldLength ~= nil then
			Looks.dressHeld(slot, heldTick, Store.holdParts, offset + Store.HELD_REGION, heldLength)
		end

		local kind: Kind? = Store.holdKinds[slot]
		local tick: number? = Store.holdVisibilityTicks[slot]
		if tick ~= nil and tick >= since then
			if kind ~= nil then
				Stretches.reveal(slot, kind, tick)
				local recordTick: number? = Store.holdRecordTicks[slot]
				if recordTick ~= nil and recordTick >= tick then
					push(slot, recordTick, Store.holdRecords, slot * RECORD_BYTES)
				end
			else
				-- No rig existed to freeze. Retain this tick against a delayed reveal after Slots.
				Stretches.hideAt(slot, tick, false)
			end
		end
	end

	Holds.clearHold(slot)
end

--[[
    Takes the slot table's entries as Volt's Slots sends them, in order:
    each announces its slot's generation, ends a life it replaces or frees,
    and lets go of the entries its slot held for that generation
--]]

function Intake.slots(entries: { Entry })
	Clock.begun("slots")

	for _, entry: Entry in entries do
		local slot: number, generation: number, rig: Reliable.Rig?, player: Instance? = Reliable.read(entry)

		Stretches.announce(slot, generation, rig ~= nil, player)
		release(slot)
	end
end

return Intake
