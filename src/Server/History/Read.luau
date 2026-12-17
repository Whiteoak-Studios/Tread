--[[
    The history's reads: a slot's Sample at a render time, its hit shapes
    placed, from the samples around it, and a sleeper's Sample lying at a place
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Constants)
local Math = require(script.Parent.Parent.Parent.Step.Math)
local Record = require(script.Parent.Parent.Parent.Codec.Record)
local Sequence = require(script.Parent.Parent.Parent.Codec.Sequence)
local Shapes = require(script.Parent.Parent.Parent.Step.Shapes)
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
local PLATFORM_LOW: number = Store.PLATFORM_LOW

-- The sample's layout and its flags, which Store gives
local SAMPLE_BYTES: number = Store.SAMPLE_BYTES
local TICK_AT: number = Store.TICK_AT
local POSITION_AT: number = Store.POSITION_AT
local YAW_AT: number = Store.YAW_AT
local PITCH_AT: number = Store.PITCH_AT
local WORD_AT: number = Store.WORD_AT
local LEAN_AT: number = Store.LEAN_AT
local EPOCH_AT: number = Store.EPOCH_AT
local FLAGS_AT: number = Store.FLAGS_AT
local LYING: number = Store.LYING
local ABSENT: number = Store.ABSENT

type Placed = Shapes.Placed
type Posture = State.Posture
type Sample = Types.Sample
type Shape = Types.Shape
type Shapes = Shapes.Shapes
type Word = StateWord.Word

local Buffers: { [number]: buffer } = Store.buffers
local Newest: { [number]: number } = Store.newest
local Oldest: { [number]: number } = Store.oldest
local Postures: { [Posture]: Shapes } = Store.postures
local Scratch: Word = Store.scratch

local Samples: { [number]: Sample } = {} -- Each slot's Sample, made on its first read
local PlacedShapes: { [number]: { [Posture]: Placed } } = {} -- Each slot's placed shapes by posture, its Sample's

local Read = {}

local function isFinite(value: number): boolean
	return type(value) == "number" and math.abs(value) < math.huge
end

local function offsetOf(tick: number): number
	return (tick % Store.capacity) * SAMPLE_BYTES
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

-- The offset of a tick's sample, erroring if its index holds another tick's, which only a broken ring could leave
local function entry(data: buffer, tick: number): number
	local offset: number = offsetOf(tick)
	if buffer.readu16(data, offset + TICK_AT) ~= tick % TICK_WRAP then
		error(`The history's ring holds no sample for tick {tick} at its index`)
	end

	return offset
end

local function absent(data: buffer, offset: number): boolean
	return bit32.btest(buffer.readu8(data, offset + FLAGS_AT), ABSENT)
end

local function platformOf(xTop: number, zTop: number): number
	return xTop + zTop * 2 ^ PLATFORM_LOW
end

local function leanOf(data: buffer, offset: number): number
	return buffer.readi8(data, offset + LEAN_AT) * Store.leanLimit / LEAN_STEPS
end

-- The aim pitch a sample holds, radians, up positive
local function pitchOf(data: buffer, offset: number): number
	return buffer.readi16(data, offset + PITCH_AT) / PITCH_SCALE
end

-- A slot's Sample and its placed shapes for each posture, made on its first read and reused from then on
local function sampleFor(slot: number): Sample
	local sample: Sample? = Samples[slot]
	if sample then
		return sample
	end

	local placed: { [Posture]: Placed } = {}

	for posture: Posture, shapes: Shapes in Postures do
		local zones: { [string]: Shape } = {}

		for name: string, shape: Shape in shapes.zones do
			zones[name] = { from = shape.from, to = shape.to, radius = shape.radius }
		end

		placed[posture] =
			{ body = { from = shapes.body.from, to = shapes.body.to, radius = shapes.body.radius }, zones = zones }
	end

	local made: Sample = {
		epoch = 0,
		position = vector.zero,
		platform = 0,
		yaw = 0,
		posture = "Stand",
		body = placed.Stand.body,
		zones = placed.Stand.zones,
	}

	PlacedShapes[slot] = placed
	Samples[slot] = made

	return made
end

--[[
    Fills a slot's Sample from a sample's values, with the posture's shapes
    placed: the word's posture, Crouch while it swims, and Downed for a
    lying sample

    @ yawSteps | the yaw in the u16's steps of the turn
    @ pitch | the aim pitch, radians, up positive
--]]

local function fill(
	slot: number,
	position: vector,
	platform: number,
	yawSteps: number,
	word: number,
	lean: number,
	pitch: number,
	epoch: number,
	lying: boolean
): Sample
	StateWord.unpack(word, Scratch)

	local posture: Posture = Shapes.posture(Scratch.posture, Scratch.mode, lying)
	local sample: Sample = sampleFor(slot)
	local placed: Placed = PlacedShapes[slot][posture]
	local yaw: number = (yawSteps % ANGLE_STEPS) / YAW_SCALE

	Shapes.place(Postures[posture], placed, position, yaw, lean, pitch)

	sample.epoch = epoch
	sample.position = position
	sample.platform = platform
	sample.yaw = yaw
	sample.posture = posture
	sample.body = placed.body
	sample.zones = placed.zones

	return sample
end

-- A slot's Sample from the one sample at a tick, nil for a tick spent in Noclip or Parked
local function answer(slot: number, data: buffer, tick: number): Sample?
	local offset: number = entry(data, tick)
	if absent(data, offset) then
		return nil
	end

	local position: vector, xTop: number, zTop: number = Record.readPosition(data, offset + POSITION_AT)

	return fill(
		slot,
		position,
		platformOf(xTop, zTop),
		buffer.readu16(data, offset + YAW_AT),
		buffer.readu16(data, offset + WORD_AT),
		leanOf(data, offset),
		pitchOf(data, offset),
		buffer.readu8(data, offset + EPOCH_AT),
		bit32.btest(buffer.readu8(data, offset + FLAGS_AT), LYING)
	)
end

--[[
    A slot's Sample between the samples at a tick and the next, nil when
    either was spent in Noclip or Parked. Position, lean and pitch go through
    Math.lerp, yaw on the shortest arc, and the earlier sample's posture
    holds until the next one's tick. An epoch change or a platform boarded
    or left between them takes effect at the next tick, so until then the
    earlier sample answers, held and never interpolated across
--]]

local function between(slot: number, data: buffer, tick: number, fraction: number): Sample?
	local first: number = entry(data, tick)
	local second: number = entry(data, tick + 1)
	if absent(data, first) or absent(data, second) then
		return nil
	end

	local epoch: number = buffer.readu8(data, first + EPOCH_AT)
	if buffer.readu8(data, second + EPOCH_AT) ~= epoch then
		return answer(slot, data, tick)
	end

	local from: vector, fromX: number, fromZ: number = Record.readPosition(data, first + POSITION_AT)
	local to: vector, toX: number, toZ: number = Record.readPosition(data, second + POSITION_AT)
	local platform: number = platformOf(fromX, fromZ)
	if platformOf(toX, toZ) ~= platform then
		return answer(slot, data, tick)
	end

	local position: vector = vector.create(
		Math.lerp(from.x, to.x, fraction),
		Math.lerp(from.y, to.y, fraction),
		Math.lerp(from.z, to.z, fraction)
	)

	local yawFrom: number = buffer.readu16(data, first + YAW_AT)
	local yawTo: number = buffer.readu16(data, second + YAW_AT)
	local yaw: number = Math.lerp(yawFrom, yawFrom + Sequence.difference(yawTo, yawFrom), fraction)
	local lean: number = Math.lerp(leanOf(data, first), leanOf(data, second), fraction)
	local pitch: number = Math.lerp(pitchOf(data, first), pitchOf(data, second), fraction)
	local lying: boolean = bit32.btest(buffer.readu8(data, first + FLAGS_AT), LYING)

	return fill(slot, position, platform, yaw, buffer.readu16(data, first + WORD_AT), lean, pitch, epoch, lying)
end

--[[
    A slot's state at a render time in relay ticks with its fraction, its
    hit shapes placed, or nil for a time the history no longer holds or one
    spent in Noclip or Parked. A time before an epoch change's tick answers
    the sample on its own side, held, and a time past the slot's newest
    sample answers that sample, never extrapolated. The Sample is the
    slot's own table, which the next read for it rewrites

    @ renderTime | relay ticks as the server counts them, unwrapped
--]]

function Read.sampleAt(slot: number, renderTime: number): Sample?
	if not Store.started then
		error("History.sampleAt ran before History.start", 2)
	elseif not Slots.valid(slot) then
		error(`History.sampleAt takes a slot from 0 to {SLOTS - 1}, not {slot}`, 2)
	elseif not isFinite(renderTime) then
		error(`History.sampleAt takes the render time as a finite number of relay ticks, not {renderTime}`, 2)
	end

	local newest: number? = Newest[slot]
	local present: number? = Store.present
	if newest == nil or present == nil then
		return nil
	end

	-- The ring reaches the history's length back from the newest tick any body wrote
	if renderTime < math.max(Oldest[slot], present - Store.capacity + 1) then
		return nil
	end

	local data: buffer = Buffers[slot]
	local tick: number = math.floor(renderTime)
	local fraction: number = renderTime - tick

	if tick >= newest then
		return answer(slot, data, newest)
	elseif fraction == 0 then
		return answer(slot, data, tick)
	end

	return between(slot, data, tick, fraction)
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
    A slot's Sample lying at a place, its Downed shapes placed there along
    the yaw as a lying sample's are, which is how a sleeper is hit. It
    reads and writes no history, and the Sample is the slot's own table,
    which the next read for it rewrites

    @ position | the feet, in world coordinates
    @ yaw | radians
--]]

function Read.lying(slot: number, position: vector, yaw: number, epoch: number): Sample
	if not Store.started then
		error("History.lying ran before History.start", 2)
	elseif not Slots.valid(slot) then
		error(`History.lying takes a slot from 0 to {SLOTS - 1}, not {slot}`, 2)
	elseif not (isFinite(position.x) and isFinite(position.y) and isFinite(position.z)) then
		error(`History.lying takes a finite position, not {position}`, 2)
	elseif not isFinite(yaw) then
		error(`History.lying takes a finite yaw in radians, not {yaw}`, 2)
	end

	local world: number = 0 -- The platform id of world coordinates, which a lying body is placed in
	local level: number = 0 -- The lean, which a lying body never has
	local unpitched: number = 0 -- The aim pitch, which a lying body never has either
	local refusal: string? = widthsRefusal(world, epoch)
	if refusal then
		error(refusal, 2)
	end

	return fill(slot, position, world, yaw * YAW_SCALE, lyingWord(epoch), level, unpitched, epoch, true)
end

return Read
