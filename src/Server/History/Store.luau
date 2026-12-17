--[[
    The history's 24 B sample layout and the state its files share: each
    slot's ring and ticks, the hit shapes, the state word's scratch, the
    settings start reads and the newest tick written
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Constants)
local Shapes = require(script.Parent.Parent.Parent.Step.Shapes)
local State = require(script.Parent.Parent.Parent.Step.State)
local StateWord = require(script.Parent.Parent.Parent.Codec.StateWord)

local EPOCH_BITS: number = 8 -- The full epoch's u8

-- A platform id's low bits ride the top of the position's X and its high bits the top of its Z, as in a record
local PLATFORM_LOW: number = Constants.RECORD_TOP_BITS
local PLATFORM_HIGH: number = Constants.PLATFORM_BITS - Constants.RECORD_TOP_BITS

-- The 24 B sample: the relay tick, the server time, the position as a record holds it with the platform's id, yaw,
-- pitch, the state word, lean, the full epoch, the flags and a spare byte
local SAMPLE_BYTES: number = 24
local TICK_AT: number = 0
local TIME_AT: number = 2
local POSITION_AT: number = 6
local YAW_AT: number = 14
local PITCH_AT: number = 16
local WORD_AT: number = 18
local LEAN_AT: number = 20
local EPOCH_AT: number = 21
local FLAGS_AT: number = 22
local SPARE_AT: number = 23

-- The flags byte's bits
local LYING: number = 1 -- A sleeper's lying sample written at wake, hit through its Downed shapes
local ABSENT: number = 2 -- A tick the body spent in Noclip or Parked, which no hit test finds

type Posture = State.Posture
type Shapes = Shapes.Shapes
type Word = StateWord.Word

local Buffers: { [number]: buffer } = {} -- Each slot's ring of samples, a tick at its tick's index, kept through its lives
local Newest: { [number]: number } = {} -- Each slot's newest tick written, nil while it holds no history
local Oldest: { [number]: number } = {} -- The tick its current history starts at
local Postures: { [Posture]: Shapes } = {} -- The shared table's hit shapes, crossed at start

-- The state word a sample holds, unpacked or packed in place
local Scratch: Word = {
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

local Store = {
	EPOCH_BITS = EPOCH_BITS,
	PLATFORM_LOW = PLATFORM_LOW,
	PLATFORM_HIGH = PLATFORM_HIGH,
	SAMPLE_BYTES = SAMPLE_BYTES,
	TICK_AT = TICK_AT,
	TIME_AT = TIME_AT,
	POSITION_AT = POSITION_AT,
	YAW_AT = YAW_AT,
	PITCH_AT = PITCH_AT,
	WORD_AT = WORD_AT,
	LEAN_AT = LEAN_AT,
	EPOCH_AT = EPOCH_AT,
	FLAGS_AT = FLAGS_AT,
	SPARE_AT = SPARE_AT,
	LYING = LYING,
	ABSENT = ABSENT,

	buffers = Buffers,
	newest = Newest,
	oldest = Oldest,
	postures = Postures,
	scratch = Scratch,

	present = nil :: number?, -- The newest relay tick any sample was written or seeded at
	capacity = 0, -- Samples a slot's ring holds, the history's length in relay ticks and the tick at its end
	startedAt = 0, -- The os.clock a sample's server time counts from
	started = false,
	leanLimit = 0, -- Degrees
}

return Store
