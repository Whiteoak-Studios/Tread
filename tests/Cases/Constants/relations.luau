--[[
    The relations the layouts rest on hold between the constants: what each
    block, record and entry fills, and the range each field's bits cover
--]]

--!strict
local Environment = require("../../Environment")

local CONSTANTS: string = "src/Constants.luau"

type Relation = { relation: string, holds: boolean }

return function (): (boolean, string | nil)
	local constants: { [string]: number } = Environment.load(CONSTANTS)

	local recordsFill: number = constants.RELAY_HEADER_BYTES + constants.MAX_RELAY_RECORDS * constants.RECORD_BYTES
	local largestReveal: number = constants.REVEAL_BYTES
		+ constants.PAST_RECORDS * constants.PAST_BYTES
		+ constants.MAX_LOOK_ENTRY
		+ constants.RECORD_BYTES

	-- The relations too long for one line, a local a clause
	local revealSize: string = "a player's reveal with a full past, both look parts and its record is at most 223 B"
	local revealsFit: string = "3 fit beside the header"
	local pastRecord: string = "a past record is its u8 age and the whole record"
	local pastCount: string = "the 7 a reveal carries are what 3 bits count"
	local pastAge: string = "each younger than the 32 ticks a client keeps"

	local relations: { Relation } = {
		{
			relation = "the header and 55 records fill 889 B of the 896 B relay block, and a 56th passes it",
			holds = recordsFill == 889
				and recordsFill <= constants.MAX_RELAY_BYTES
				and recordsFill + constants.RECORD_BYTES > constants.MAX_RELAY_BYTES,
		},

		{
			relation = "a relay block's section counts are u8s, so a section holds at most 255 entries",
			holds = constants.MAX_SECTION_ENTRIES == 2 ^ constants.BYTE_BITS - 1,
		},

		{
			relation = "12 bits of slot hold the 4,096 slots, and slot and generation fill the record's u16",
			holds = 2 ^ constants.SLOT_BITS == constants.SLOTS
				and constants.SLOTS == 4096
				and constants.SLOT_BITS + constants.GENERATION_BITS == 16,
		},

		{
			relation = "4 bits of generation wrap through 16 lives, half of them each way round in a compare",
			holds = 2 ^ constants.GENERATION_BITS == constants.GENERATIONS
				and constants.GENERATIONS == 16
				and constants.HALF_GENERATIONS * 2 == constants.GENERATIONS,
		},

		{
			relation = "20 bits at 1/64 stud cover the ±8,192-stud play bound",
			holds = 2 ^ constants.RECORD_POSITION_BITS * constants.RECORD_QUANTUM == 2 * constants.PLAY_BOUND,
		},

		{
			relation = "the record's u16 Y at 1/32 stud spans its window from -1,024 to 1,024 studs",
			holds = 2 ^ 16 * constants.RECORD_HEIGHT_QUANTUM == constants.HEIGHT_MAX - constants.HEIGHT_MIN,
		},

		{
			relation = "OwnerState's i24 position at 1/512 stud reaches the play bound",
			holds = 2 ^ 23 * constants.POSITION_QUANTUM >= constants.PLAY_BOUND,
		},

		{
			relation = "OwnerState's i16 velocity at 1/64 stud a second reaches 512 studs a second",
			holds = constants.VELOCITY_LIMIT == 512,
		},

		{
			relation = "the 4 bits above the position in X and Z hold a 7-bit platform index and a 1-bit selector",
			holds = constants.RECORD_POSITION_BITS + constants.RECORD_TOP_BITS == 24
				and constants.PLATFORM_BITS + 1 == 2 * constants.RECORD_TOP_BITS
				and constants.MAX_PLATFORMS == 127,
		},

		{
			relation = "slot and generation, X, Z, Y, yaw, pitch, the state word and the last byte fill the 16 B record",
			holds = 2 + 3 + 3 + 2 + 2 + 1 + 2 + 1 == constants.RECORD_BYTES,
		},

		{
			relation = "the state word's fields and its three flags fill its u16, the mode's bits with one value spare",
			holds = constants.MODE_BITS
						+ constants.POSTURE_BITS
						+ constants.WATER_BITS
						+ 2 * constants.COUNTER_BITS
						+ constants.EPOCH_BITS
						+ 3
					== 16
				and 2 ^ constants.MODE_BITS - 7 == 1,
		},

		{
			relation = "OwnerState's u8 full epoch wraps at 256, a whole number of wraps of the word's 2-bit parity",
			holds = constants.EPOCHS == 2 ^ constants.BYTE_BITS and constants.EPOCHS % 2 ^ constants.EPOCH_BITS == 0,
		},

		{
			relation = "OwnerState's own fields fill 42 B, and with both game blocks at their bounds 92 B",
			holds = 2 + 2 + 1 + 3 * 3 + 3 * 2 + 2 + 2 + 1 + 1 + 1 + 1 + 1 + 3 + 3 + 1 + 1 + 1 + 1 + 1 + 2
					== constants.OWNER_STATE_BYTES
				and constants.MAX_OWNER_STATE == 92,
		},

		{
			relation = "a command's own fields fill 11 B, and its pitch limit is a quarter turn",
			holds = 1 + 1 + 2 + 2 + 2 + 1 + 1 + 1 == constants.COMMAND_BYTES
				and constants.PITCH_LIMIT * 4 == constants.ANGLE_STEPS,
		},

		{
			relation = "90° of pitch steps to a command's pitch limit and to a record's 127 steps",
			holds = math.round(constants.COMMAND_PITCH_SCALE * math.pi / 2) == constants.PITCH_LIMIT
				and math.round(constants.RECORD_PITCH_SCALE * math.pi / 2) == constants.RECORD_PITCH_STEPS,
		},

		{
			relation = "a u16's two bytes hold 65,536 values, the steps a yaw counts a turn in",
			holds = 2 ^ (2 * constants.BYTE_BITS) == constants.U16_VALUES
				and constants.U16_VALUES == 65536
				and constants.ANGLE_STEPS == constants.U16_VALUES,
		},

		{
			relation = "a look entry is 4 B with one part's prefix and at most 85 B with both parts",
			holds = constants.LOOK_ENTRY_BYTES + constants.PREFIX_BYTES == 4 and constants.MAX_LOOK_ENTRY == 85,
		},

		{
			relation = `{revealSize}, and {revealsFit}`,
			holds = largestReveal == 223
				and constants.RELAY_HEADER_BYTES + 3 * largestReveal <= constants.MAX_RELAY_BYTES
				and constants.RELAY_HEADER_BYTES + 4 * largestReveal > constants.MAX_RELAY_BYTES,
		},

		{
			relation = `{pastRecord}, and {pastCount}, {pastAge}`,
			holds = 1 + constants.RECORD_BYTES == constants.PAST_BYTES
				and constants.PAST_RECORDS == 2 ^ 3 - 1
				and constants.PAST_RECORDS < constants.CHANGE_DEPTH,
		},

		{
			relation = "a footstep entry's X, Z, Y and ground material fill its 10 B",
			holds = 3 + 3 + 2 + 2 == constants.FOOTSTEP_BYTES,
		},

		{
			relation = "a change's id, base and mask fill its 4 B, 221 of which fit beside the header, over 32 kept ticks",
			holds = 2 + 1 + 1 == constants.CHANGE_HEADER_BYTES
				and (constants.MAX_RELAY_BYTES - constants.RELAY_HEADER_BYTES) // constants.CHANGE_HEADER_BYTES == 221
				and constants.CHANGE_DEPTH == 32,
		},

		{
			relation = "a tap block reaches the top of the u16 length in front of it",
			holds = constants.TAP_BLOCK_BYTES == 2 ^ 16 - 1,
		},

		{
			relation = "the moderator's feed is at most 142 B",
			holds = constants.MAX_FEED == 142,
		},

		{
			relation = "a slide's cast reaches past its move by more than the skin, so a near miss inside the skin is seen",
			holds = constants.CAST_REACH > constants.SKIN,
		},

		{
			relation = "a resting body finds its ground within two skins, its own and its ground's",
			holds = constants.SKINS == 2 * constants.SKIN,
		},

		{
			relation = "depenetration's distances double from its first to a whole hull width at its last",
			holds = constants.DEPENETRATION_FIRST * 2 ^ (constants.DEPENETRATION_STEPS - 1) == 1,
		},

		{
			relation = "a keyframe opens with 12 B, and each character takes 19 B and each platform 5 B",
			holds = 2 + 4 + 2 + 2 + 2 == constants.KEYFRAME_HEADER_BYTES
				and constants.KEYFRAME_CHARACTER_BYTES == 19
				and 1 + 4 == constants.KEYFRAME_PLATFORM_BYTES,
		},

		{
			relation = "the whole slot table goes out in at most 17 messages",
			holds = math.ceil(constants.SLOTS / constants.MAX_SLOT_ENTRIES) == 17,
		},

		{
			relation = "every i8 step count is the 127 an i8 holds each way, and the nibble's head levels its 7",
			holds = constants.LEAN_STEPS == 2 ^ 7 - 1
				and constants.HEAD_STEPS == 2 ^ 7 - 1
				and constants.RECORD_PITCH_STEPS == 2 ^ 7 - 1
				and constants.MOVE_STEPS == 2 ^ 7 - 1
				and constants.PUSH_STEPS == 2 ^ 7 - 1
				and constants.HEAD_LEVELS == 2 ^ 3 - 1,
		},

		{
			relation = "OwnerState's u8 eye height at 1/32 stud reaches the 7.96875 studs Config holds every eye height to",
			holds = (2 ^ constants.EYE_BITS - 1) * constants.EYE_QUANTUM == 7.96875,
		},

		{
			relation = "the step's timers stop at the 255 OwnerState's u8 holds",
			holds = constants.TIMER_LIMIT == 2 ^ 8 - 1,
		},

		{
			relation = "FNV-1a's prime is 2^24 plus a rest small enough that a 32-bit hash times it stays under 2^53",
			holds = constants.FNV_PRIME > 2 ^ 24
				and (constants.FNV_PRIME - 2 ^ 24) * 2 ^ 32 < 2 ^ 53
				and constants.FNV_OFFSET < 2 ^ 32,
		},
	}

	for _, row: Relation in relations do
		if not row.holds then
			return false, `The layouts rest on {row.relation}, which the constants break`
		end
	end

	return true, nil
end
