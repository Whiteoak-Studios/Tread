--[[
    Every constant in src/Constants.luau holds the value the design gives
    it, a number from its layouts or a name, and the module holds none this
    case lacks
--]]

--!strict
local Environment = require("../../Environment")

local CONSTANTS: string = "src/Constants.luau"

-- Each constant's value, as the layout it bounds gives it
local EXPECTED: { [string]: number } = {
	CODEC_VERSION = 2,
	PREFIX_BYTES = 1,
	BYTE_BITS = 8,
	U16_VALUES = 65536,
	POSITION_QUANTUM = 1 / 512,
	POSITION_LIMIT = 16384,
	VELOCITY_QUANTUM = 1 / 64,
	VELOCITY_LIMIT = 512,
	EYE_QUANTUM = 1 / 32,
	EYE_BITS = 8,
	TIMER_LIMIT = 255,
	EXACT_EVERY = 10,
	SKIN = 0.02,
	SKINS = 0.04,
	MAX_BUMPS = 4,
	CAST_REACH = 0.5,
	MIN_CREASE = 1e-3,
	DEPENETRATION_FIRST = 1 / 1024,
	DEPENETRATION_STEPS = 11,
	PLAY_BOUND = 8192,
	ANGLE_STEPS = 65536,
	YAW_SCALE = 65536 / (2 * math.pi),
	PITCH_LIMIT = 16384,
	COMMAND_PITCH_SCALE = 16384 / (math.pi / 2),
	LEAN_STEPS = 127,
	HEAD_STEPS = 127,
	HEAD_LEVELS = 7,
	RECORD_PITCH_STEPS = 127,
	RECORD_PITCH_SCALE = 127 / (math.pi / 2),
	MAX_COMMANDS = 8,
	MOVE_REPEATS = 2,
	COMMAND_BYTES = 11,
	CHECK_BYTES = 4,
	MOVE_STEPS = 127,
	ACK_MASK_BITS = 16,
	FIRST_SEQUENCE = 1,
	MAX_COMMAND_FIELDS = 64,
	MAX_SERVER_SET = 16,
	MAX_RULE_STATE = 32,
	MAX_LOOK = 64,
	MAX_HELD = 16,
	OWNER_STATE_BYTES = 42,
	MAX_OWNER_STATE = 92,
	EPOCHS = 256,
	OWNER_ACK_BYTES = 5,
	MODE_BITS = 3,
	POSTURE_BITS = 2,
	WATER_BITS = 2,
	COUNTER_BITS = 2,
	EPOCH_BITS = 2,
	MOVE_MODE_BITS = 2,
	RECORD_BYTES = 16,
	RECORD_POSITION_BITS = 20,
	RECORD_TOP_BITS = 4,
	RECORD_QUANTUM = 1 / 64,
	RECORD_HEIGHT_QUANTUM = 1 / 32,
	HEIGHT_MIN = -1024,
	HEIGHT_MAX = 1024,
	SLOT_BITS = 12,
	GENERATION_BITS = 4,
	SLOTS = 4096,
	GENERATIONS = 16,
	HALF_GENERATIONS = 8,
	PLATFORM_BITS = 7,
	MAX_PLATFORMS = 127,
	MAX_RELAY_BYTES = 896,
	RELAY_HEADER_BYTES = 9,
	MAX_SECTION_ENTRIES = 255,
	REVEAL_BYTES = 3,
	PAST_RECORDS = 7,
	PAST_BYTES = 17,
	HIDE_BYTES = 3,
	MAX_RELAY_RECORDS = 55,
	LOOK_ENTRY_BYTES = 3,
	MAX_LOOK_ENTRY = 85,
	FOOTSTEP_BYTES = 10,
	MAX_WATCHERS = 31,
	CHANGE_HEADER_BYTES = 4,
	CHANGE_BASE_AT = 2,
	CHANGE_MASK_AT = 3,
	CHANGE_DEPTH = 32,
	TAP_BLOCK_BYTES = 65535,
	MAX_BANDS = 8,
	MAX_CROWD = 65535,
	PLAYER_RAYS = 6,
	LYING_RAYS = 3,
	MAX_SLOT_ENTRIES = 255,
	PUSH_STEPS = 127,
	FEED_LOOK_BYTES = 6,
	MAX_FEED = 142,
	KEYFRAME_HEADER_BYTES = 12,
	KEYFRAME_CHARACTER_BYTES = 19,
	KEYFRAME_PLATFORM_BYTES = 5,
	FNV_OFFSET = 0x811C9DC5,
	FNV_PRIME = 0x01000193,
}

-- Each constant that is a name, and the name
local NAMES: { [string]: string } = {
	RAGDOLL_GROUP = "TreadRagdoll",
}

return function (): (boolean, string | nil)
	local constants: { [string]: any } = Environment.load(CONSTANTS)

	for name: string, value: number in EXPECTED do
		local held: any = constants[name]
		if type(held) ~= "number" then
			return false, `{name} is a {type(held)}, not a number`
		end

		if held ~= value then
			return false, `{name} is {held}, where its layout gives {value}`
		end
	end

	for name: string, value: string in NAMES do
		if constants[name] ~= value then
			return false, `{name} is {constants[name]}, not the name {value}`
		end
	end

	for name: string in constants do
		if EXPECTED[name] == nil and NAMES[name] == nil then
			return false, `{name} is a constant this case gives no value for`
		end
	end

	return true, nil
end
