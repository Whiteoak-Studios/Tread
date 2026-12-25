--[[
    The history's writes: each slot's ring of 24 B samples, a body's sample
    each relay tick, a woken sleeper's lying sample seeded, a slot's history
    dropped, and the bytes the rings hold together
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Constants)
local Math = require(script.Parent.Parent.Parent.Step.Math)
local Record = require(script.Parent.Parent.Parent.Codec.Record)
local Slots = require(script.Parent.Parent.Slots)
local State = require(script.Parent.Parent.Parent.Step.State)
local StateWord = require(script.Parent.Parent.Parent.Codec.StateWord)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.History)

local SLOTS: number = Constants.SLOTS
local ANGLE_STEPS: number = Constants.ANGLE_STEPS
local YAW_SCALE: number = Constants.YAW_SCALE -- Steps a radian of yaw
local PITCH_SCALE: number = Constants.COMMAND_PITCH_SCALE -- Steps a radian of pitch, a quarter turn at 90°
local LEAN_STEPS: number = Constants.LEAN_STEPS
local TICK_WRAP: number = Constants.U16_VALUES -- The ticks a sample's u16 tick holds
local EPOCH_BITS: number = Store.EPOCH_BITS
local TIME_WRAP: number = 2 ^ 32 -- The milliseconds a sample's u32 server time holds
local MILLISECONDS: number = Math.MILLISECONDS -- A second's
local PLATFORM_LOW: number = Store.PLATFORM_LOW
local PLATFORM_HIGH: number = Store.PLATFORM_HIGH

-- The sample's layout and its flags, which Store gives
local SAMPLE_BYTES: number = Store.SAMPLE_BYTES
local TICK_AT: number = Store.TICK_AT
local TIME_AT: number = Store.TIME_AT
local POSITION_AT: number = Store.POSITION_AT
local YAW_AT: number = Store.YAW_AT
local PITCH_AT: number = Store.PITCH_AT
local WORD_AT: number = Store.WORD_AT
local LEAN_AT: number = Store.LEAN_AT
local EPOCH_AT: number = Store.EPOCH_AT
local FLAGS_AT: number = Store.FLAGS_AT
local SPARE_AT: number = Store.SPARE_AT
local LYING: number = Store.LYING
local ABSENT: number = Store.ABSENT

type Lying = Types.Lying
type State = State.State
type Word = StateWord.Word

local Buffers: { [number]: buffer } = Store.buffers
local Newest: { [number]: number } = Store.newest
local Oldest: { [number]: number } = Store.oldest
local Scratch: Word = Store.scratch

local Bytes: number = 0 -- The bytes every slot's ring holds together, each ring kept from its first write

local Ring = {}

local function isWhole(value: number): boolean
	return type(value) == "number" and value >= 0 and value % 1 == 0
end

local function offsetOf(tick: number): number
	return (tick % Store.capacity) * SAMPLE_BYTES
end

local function bufferFor(slot: number): buffer
	local data: buffer? = Buffers[slot]
	if data then
		return data
	end

	local made: buffer = buffer.create(Store.capacity * SAMPLE_BYTES)
	Buffers[slot] = made
	Bytes += buffer.len(made)

	return made
end

-- The refusal of a platform or an epoch the sample's bits don't hold, built only then, or nil, raised by the member
local function widthsRefusal(platform: number, epoch: number): string?
	if bit32.extract(platform, 0, Constants.PLATFORM_BITS) ~= platform then
		return `A sample's platform is 0 to {Constants.MAX_PLATFORMS}, not {platform}`
	elseif bit32.extract(epoch, 0, EPOCH_BITS) ~= epoch then
		return `A sample's epoch is a u8 from 0 to {2 ^ EPOCH_BITS - 1}, not {epoch}`
	end

	return nil
end

-- Moves the newest tick any sample names on to a tick past it
local function advance(tick: number)
	local present: number? = Store.present
	if present == nil or tick > present then
		Store.present = tick
	end
end

--[[
    Writes one sample at its tick's index, each value in the unit the step
    or the lying sample gives it, its platform and epoch already checked
--]]

local function encode(
	data: buffer,
	tick: number,
	position: vector,
	platform: number,
	yaw: number,
	pitch: number,
	word: number,
	lean: number,
	epoch: number,
	flags: number
)
	local offset: number = offsetOf(tick)
	local time: number = math.floor((os.clock() - Store.startedAt) * MILLISECONDS) % TIME_WRAP
	local xTop: number = bit32.extract(platform, 0, PLATFORM_LOW)
	local zTop: number = bit32.extract(platform, PLATFORM_LOW, PLATFORM_HIGH)

	buffer.writeu16(data, offset + TICK_AT, tick % TICK_WRAP)
	buffer.writeu32(data, offset + TIME_AT, time)
	Record.writePosition(position, xTop, zTop, data, offset + POSITION_AT)
	buffer.writeu16(data, offset + YAW_AT, math.round(yaw * YAW_SCALE) % ANGLE_STEPS)
	buffer.writei16(
		data,
		offset + PITCH_AT,
		math.clamp(math.round(pitch * PITCH_SCALE), -Constants.PITCH_LIMIT, Constants.PITCH_LIMIT)
	)
	buffer.writeu16(data, offset + WORD_AT, word)
	buffer.writei8(
		data,
		offset + LEAN_AT,
		math.clamp(math.round(lean / Store.leanLimit * LEAN_STEPS), -LEAN_STEPS, LEAN_STEPS)
	)
	buffer.writeu8(data, offset + EPOCH_AT, epoch)
	buffer.writeu8(data, offset + FLAGS_AT, flags)
	buffer.writeu8(data, offset + SPARE_AT, 0)
end

-- Copies the sample at one tick's index to another tick's, as that tick's
local function hold(data: buffer, from: number, tick: number)
	local offset: number = offsetOf(tick)

	buffer.copy(data, offset, data, offsetOf(from), SAMPLE_BYTES)
	buffer.writeu16(data, offset + TICK_AT, tick % TICK_WRAP)
end

--[[
    Writes a body's sample for a relay tick, from the state the tick's step
    left. A body in Noclip or Parked gets a tick no hit test finds. A tick
    past the slot's last sample holds that sample at every tick between,
    so an idle NPC's last sample answers for every time since it stopped

    @ tick | the relay tick as the server counts it, unwrapped, newer than the slot's last
    @ pitch | the pitch of the command it stepped, radians, since the state holds none
    @ platformAt | the ridden platform's position at the tick, which a rider's sample is held relative to
--]]

function Ring.write(slot: number, tick: number, state: State, pitch: number, platformAt: vector?)
	if not Store.started then
		error("History.write ran before History.start", 2)
	elseif not Slots.valid(slot) then
		error(`History.write takes a slot from 0 to {SLOTS - 1}, not {slot}`, 2)
	elseif not isWhole(tick) then
		error(`History.write takes the relay tick as a whole number of 0 or more, not {tick}`, 2)
	end

	local newest: number? = Newest[slot]
	if newest and tick <= newest then
		error(`History.write took tick {tick} for slot {slot}, which already holds tick {newest}`, 2)
	end

	local refusal: string? = widthsRefusal(state.platform, state.epoch)
	if refusal then
		error(refusal, 2)
	end

	local position: vector = state.position
	if state.platform ~= 0 then
		if platformAt == nil then
			error(`Slot {slot} rides platform {state.platform}, so its sample needs the platform's position`, 2)
		end

		position -= platformAt
	end

	-- Every refusal comes before the ring changes, so a refused write leaves the slot as it was
	local word: number = StateWord.pack(state)
	local flags: number = state.moveMode == "Walk" and 0 or ABSENT
	local data: buffer = bufferFor(slot)

	-- Before the new sample, which may land on the last one's index
	if newest then
		for held: number = math.max(newest + 1, tick - Store.capacity + 1), tick - 1 do
			hold(data, newest, held)
		end
	else
		Oldest[slot] = tick
	end

	encode(data, tick, position, state.platform, state.facing, pitch, word, state.lean, state.epoch, flags)

	Newest[slot] = tick
	advance(tick)
end

-- The state word a lying sample holds: Downed in Ground with nothing else set, beside the epoch's parity
local function lyingWord(epoch: number): number
	Scratch.mode = "Ground"
	Scratch.posture = "Downed"
	Scratch.sprint = false
	Scratch.aim = false
	Scratch.waterLevel = "Dry"
	Scratch.jumps = 0
	Scratch.lands = 0
	Scratch.heavy = false
	Scratch.epoch = epoch

	return StateWord.pack(Scratch)
end

--[[
    Writes a woken sleeper's lying sample, flagged lying, so it answers
    with the Downed shapes for every time the history holds up to the
    tick, and replaces whatever the slot held. The wake bumps the epoch,
    so no read crosses from it to the woken character's own samples

    @ tick | the relay tick of the wake, which the woken character's first write must pass
--]]

function Ring.seed(slot: number, tick: number, lying: Lying)
	if not Store.started then
		error("History.seed ran before History.start", 2)
	elseif not Slots.valid(slot) then
		error(`History.seed takes a slot from 0 to {SLOTS - 1}, not {slot}`, 2)
	elseif not isWhole(tick) then
		error(`History.seed takes the relay tick as a whole number of 0 or more, not {tick}`, 2)
	end

	local refusal: string? = widthsRefusal(lying.platform, lying.epoch)
	if refusal then
		error(refusal, 2)
	end

	local data: buffer = bufferFor(slot)
	local first: number = tick - Store.capacity + 1
	encode(data, first, lying.position, lying.platform, lying.yaw, 0, lyingWord(lying.epoch), 0, lying.epoch, LYING)

	for held: number = first + 1, tick do
		hold(data, first, held)
	end

	Oldest[slot] = first
	Newest[slot] = tick
	advance(tick)
end

--[[
    Drops a slot's history, for a death, a leave or a sleep, so it answers
    no read until its next life writes. The slot keeps its buffer
--]]

function Ring.clear(slot: number)
	if not Slots.valid(slot) then
		error(`History.clear takes a slot from 0 to {SLOTS - 1}, not {slot}`, 2)
	end

	Newest[slot] = nil
	Oldest[slot] = nil
end

--[[
    The bytes the history holds, every slot's ring of samples together,
    which stats reads
--]]

function Ring.bytes(): number
	return Bytes
end

return Ring
