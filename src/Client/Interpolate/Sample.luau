--[[
    A remote slot's drawn state at the render time from its ring, standing
    between two samples or lying where a sleeper or a body lies or falls,
    and the draw over any window of samples a clip shares
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Codec.Block)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Math = require(script.Parent.Parent.Parent.Step.Math)
local Record = require(script.Parent.Parent.Parent.Codec.Record)
local Sequence = require(script.Parent.Parent.Parent.Codec.Sequence)
local State = require(script.Parent.Parent.Parent.Step.State)
local StateWord = require(script.Parent.Parent.Parent.Codec.StateWord)
local Store = require(script.Parent.Store)
local World = require(script.Parent.Parent.Parent.Step.World)

local SLOTS: number = Constants.SLOTS
local RECORD_BYTES: number = Constants.RECORD_BYTES
local RING: number = Store.RING
local TICK_BYTES: number = Store.TICK_BYTES
local YAW_STEPS: number = Constants.YAW_SCALE -- Steps a radian of yaw, the units Sequence wraps
local REACH: number = 2 -- The last two samples' fraction one interval past the newer, where extrapolation stops

type Kind = Block.Kind
type Record = Record.Record
type State = State.State
type Word = StateWord.Word
type World = State.World

local Kinds: { [number]: Kind } = Store.kinds
local FallTicks: { [number]: number } = Store.fallTicks
local FallFrom: { [number]: vector } = Store.fallFrom
local FallFromYaws: { [number]: number } = Store.fallFromYaws
local FallTo: { [number]: vector } = Store.fallTo
local FallToYaws: { [number]: number } = Store.fallToYaws

-- What the reads reuse, so a pose makes no table
local Older: Record = Record.new()
local Newer: Record = Record.new()
local Earlier: Record = Record.new()
local Other: Word = {
	mode = "Ground",
	posture = "Stand",
	sprint = false,
	aim = false,
	waterLevel = "Dry",
	jumps = 0,
	lands = 0,
	heavy = false,
	epoch = 0,
}

local Sample = {}

-- A ring sample's tick and its record's offset, the sample back from the newest at head, base the ring's first
local function tickOf(ticks: buffer, base: number, head: number, back: number): number
	return buffer.readf64(ticks, (base + (head - back) % RING) * TICK_BYTES)
end

local function recordOf(base: number, head: number, back: number): number
	return (base + (head - back) % RING) * RECORD_BYTES
end

-- Falls keeps its own gravityAt and falling for a sleeper's move, and a pose draws these each frame in this file

--[[
    The gravity the client's world gives a relay tick of the render clock.
    The tick is placed by its u16 wrap against the world's clock, the
    server's simulation tick unwrapped, which stays far inside half a wrap
    of every tick a fall is drawn at, then counted in simulation ticks
--]]

local function gravityAt(tick: number): number
	local world: World? = Store.clientWorld
	if not world then
		error("Interpolate drew a fall before Interpolate.start")
	end

	local clock: number = world.clock * Store.rate / Store.simulationRate
	local relay: number = clock + Sequence.difference(tick, clock)

	return World.gravityFor(world, relay * Store.simulationRate / Store.rate)
end

--[[
    Where a sleeper's fall from where it lay to where it moved puts it at a
    relay tick, with its yaw in radians, turned the shortest way by the
    share of the fall done, under the gravity given. Before the fall's own
    tick it lies where it was

    @ start | the relay tick the fall starts at, its move's
    @ gravity | studs/s², above 0, the gravity to draw it under at that tick
--]]

local function fall(
	from: vector,
	fromYaw: number,
	to: vector,
	toYaw: number,
	start: number,
	tick: number,
	gravity: number
): (vector, number)
	local elapsed: number = (tick - start) / Store.rate
	if elapsed < 0 then
		return from, fromYaw
	end

	local at: vector, fraction: number = Math.fall(from, to, gravity, elapsed)
	local fromSteps: number = fromYaw * YAW_STEPS
	local toSteps: number = fromSteps + Sequence.difference(toYaw * YAW_STEPS, fromSteps)

	return at, (Math.lerp(fromSteps, toSteps, fraction) % Constants.ANGLE_STEPS) / YAW_STEPS
end
Sample.fall = fall

--[[
    Where a moved sleeper's fall puts it at a tick, with its yaw, turned the
    shortest way from where it lay by the share of the fall done, under the
    gravity in force at that tick. Before the move's tick it lies where it
    was, since a move that isn't downward is done at once
--]]

local function falling(slot: number, tick: number): (vector, number)
	local start: number = FallTicks[slot]
	local gravity: number = gravityAt(tick)

	return fall(FallFrom[slot], FallFromYaws[slot], FallTo[slot], FallToYaws[slot], start, tick, gravity)
end

--[[
    Lays a drawn state down as a sleeper or a body lies: on the ground in
    the Downed posture and at rest, with no sprint, aim or lean, so its rig
    plays the game's downed clip whatever the record holds
--]]

local function lying(into: State)
	into.mode = "Ground"
	into.posture = "Downed"
	into.grounded = true
	into.velocity = vector.zero
	into.sprint = false
	into.aim = false
	into.lean = 0
end
Sample.lying = lying

--[[
    Fills into with a sleeper's or a body's drawn state, lying: at the
    record at or before the render time, or along its newest move's fall,
    which holds where it lay until the render time reaches the move's tick
--]]

local function poseLying(slot: number, into: State, base: number, head: number, count: number): boolean
	local ticks: buffer = Store.ringTicks
	local renderTime: number = Store.renderTime
	local back: number = 0
	while back < count and tickOf(ticks, base, head, back) > renderTime do
		back += 1
	end

	local falls: boolean = FallTicks[slot] ~= nil
	if back == count and not falls then
		return false
	end

	Record.read(Store.ringRecords, recordOf(base, head, math.min(back, count - 1)), Older, Store.lookLimits)
	StateWord.unpack(Older.word, into)
	into.platform = Older.platform

	if falls then
		into.position, into.facing = falling(slot, renderTime)
	else
		into.position = Older.position
		into.facing = Older.yaw
	end

	lying(into)

	return true
end

--[[
    Fills into with a standing character's drawn state at a render time
    from a window of its samples, and gives whether it has one, with the
    aim pitch in radians and the head offset in degrees, as pose does for a
    live slot's ring. The window is count samples, the newest at head, each
    sample back from it at base + (head - back) % 8 of ticks, f64 relay
    ticks, and records, 16 B each, so a live ring and a contiguous run,
    head count - 1, both serve

    @ at | the render time, in relay ticks with their fraction
--]]

local function sample(
	ticks: buffer,
	records: buffer,
	base: number,
	head: number,
	count: number,
	at: number,
	into: State
): (boolean, number, number, number)
	if not Store.started then
		error("Interpolate.sample ran before Interpolate.start", 2)
	elseif not (count >= 0 and count <= RING) then
		error(`Interpolate.sample takes a window of 0 to {RING} samples, not {count}`, 2)
	end

	-- How far back from the newest the last sample at or before the render time sits
	local back: number = 0
	while back < count and tickOf(ticks, base, head, back) > at do
		back += 1
	end

	if back == count then
		return false, 0, 0, 0
	end

	-- Between it and the next newer sample, or past the newest along the last two, or one sample alone
	local older: number = back
	local newer: number = back - 1
	if back == 0 then
		older = math.min(1, count - 1)
		newer = 0
	end

	local olderTick: number = tickOf(ticks, base, head, older)
	local newerTick: number = tickOf(ticks, base, head, newer)
	Record.read(records, recordOf(base, head, older), Older, Store.lookLimits)
	Record.read(records, recordOf(base, head, newer), Newer, Store.lookLimits)

	local from: Record = back == 0 and Newer or Older
	local other: Record = back == 0 and Older or Newer
	StateWord.unpack(from.word, into)
	StateWord.unpack(other.word, Other)

	-- The sample at or before the render time is drawn as it is, and never toward one on another platform or epoch
	local span: number = newerTick - olderTick
	local t: number = back == 0 and 1 or 0
	local still: boolean = span <= 0 or Older.platform ~= Newer.platform or into.epoch ~= Other.epoch

	if not still and back == 0 then
		-- Past the newest, along the last two for one interval more, where it holds
		t = math.min((at - olderTick) / span, REACH)
	elseif not still then
		-- A move from rest began inside the interval the samples after it keep, not across the gap from rest
		if older + 1 < count and newer > 0 then
			Record.read(records, recordOf(base, head, older + 1), Earlier, Store.lookLimits)

			if Earlier.position == Older.position then
				span = math.min(span, tickOf(ticks, base, head, newer - 1) - newerTick)
			end
		end

		t = (at - (newerTick - span)) / span

		if t < 0 then
			t = 0
			still = true
		end
	end

	local olderAt: vector = Older.position
	local newerAt: vector = Newer.position
	local olderYaw: number = Older.yaw * YAW_STEPS
	local newerYaw: number = olderYaw + Sequence.difference(Newer.yaw * YAW_STEPS, olderYaw)
	local yaw: number = Math.lerp(olderYaw, newerYaw, t)

	into.position = vector.create(
		Math.lerp(olderAt.x, newerAt.x, t),
		Math.lerp(olderAt.y, newerAt.y, t),
		Math.lerp(olderAt.z, newerAt.z, t)
	)
	into.facing = (yaw % Constants.ANGLE_STEPS) / YAW_STEPS
	into.lean = Math.lerp(Older.lean, Newer.lean, t)
	into.platform = from.platform
	into.grounded = into.mode == "Ground" or into.mode == "Slide"

	if still then
		into.velocity = vector.zero
	else
		into.velocity = (newerAt - olderAt) * (Store.rate / span)
	end

	local pitch: number = Math.lerp(Older.pitch, Newer.pitch, t)
	local headYaw: number = Math.lerp(Older.headYaw, Newer.headYaw, t)
	local headPitch: number = Math.lerp(Older.headPitch, Newer.headPitch, t)

	return true, pitch, headYaw, headPitch
end
Sample.sample = sample

--[[
    Fills into with a remote slot's drawn state at the render time and
    gives whether it has one, with the aim pitch in radians and the head
    offset's yaw and pitch in degrees, which a state holds none of. Every
    value goes through the one lerp, yaw on the shortest arc, and velocity
    comes from the two samples drawn between. The state word, its epoch the
    2-bit parity, the platform and grounded come from the sample at or
    before the render time; nothing else changes. A sleeper or a body is
    drawn lying, with no aim pitch or head offset
--]]

function Sample.pose(slot: number, into: State): (boolean, number, number, number)
	if not Store.started then
		error("Interpolate.pose ran before Interpolate.start", 2)
	elseif not (slot >= 0 and slot < SLOTS and slot % 1 == 0) then
		error(`Interpolate.pose takes a slot from 0 to {SLOTS - 1}, not {slot}`, 2)
	end

	local count: number = buffer.readu8(Store.ringCounts, slot)
	if count == 0 then
		return false, 0, 0, 0
	end

	local base: number = slot * RING
	local head: number = buffer.readu8(Store.ringHeads, slot)

	local kind: Kind? = Kinds[slot]
	if kind == "Sleeper" or kind == "Body" then
		return poseLying(slot, into, base, head, count), 0, 0, 0
	end

	return sample(Store.ringTicks, Store.ringRecords, base, head, count, Store.renderTime, into)
end

return Sample
