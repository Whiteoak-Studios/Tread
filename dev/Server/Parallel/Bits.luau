--[[
    The parallel probes' bits: a seeded xorshift generator drawing numbers
    from exact operations alone, and FNV-1a over a stream's 32-bit words, so
    every VM draws the same inputs and gives the same hash
--]]

--!strict
--!native
local WORD: number = 4294967296 -- 2^32
local WORD_BYTES: number = 4
local FNV_OFFSET: number = 2166136261
local FNV_SHIFT: number = 24 -- The FNV prime is 2^24 + 403, multiplied in two exact parts
local FNV_LOW: number = 403
local XORSHIFT_LEFT: number = 13
local XORSHIFT_RIGHT: number = 17
local XORSHIFT_LAST: number = 5
local UPPER_SHIFT: number = 5 -- Keeps a word's top 27 bits
local LOWER_SHIFT: number = 6 -- Keeps a word's top 26 bits
local UPPER_SCALE: number = 67108864 -- 2^26, above the lower 26 bits
local FRACTION_SCALE: number = 9007199254740992 -- 2^53

-- The xorshift generator's state, which a run starts from its seed and every word drawn moves on
export type Draw = { state: number }

local Bits = {
	WORD_BYTES = WORD_BYTES, -- The bytes of each word fnv hashes
}

-- The generator from a seed, which xorshift needs whole, inside 32 bits and above zero
function Bits.seeded(seed: number): Draw
	if seed ~= seed // 1 or seed < 1 or seed >= WORD then
		error(`A seed must be a whole number from 1 to {WORD - 1}, and got {seed}`)
	end

	return { state = seed }
end

-- The generator's next 32-bit word, its state moved on by one xorshift
local function nextWord(draw: Draw): number
	local state: number = draw.state
	state = bit32.bxor(state, bit32.lshift(state, XORSHIFT_LEFT))
	state = bit32.bxor(state, bit32.rshift(state, XORSHIFT_RIGHT))
	state = bit32.bxor(state, bit32.lshift(state, XORSHIFT_LAST))
	draw.state = state

	return state
end

Bits.nextWord = nextWord

--[[
    A number from low to high carrying 53 random bits, built from two words
    with exact operations only, so every VM draws the same inputs
--]]

function Bits.uniform(draw: Draw, low: number, high: number): number
	local upper: number = bit32.rshift(nextWord(draw), UPPER_SHIFT)
	local lower: number = bit32.rshift(nextWord(draw), LOWER_SHIFT)

	return low + (high - low) * ((upper * UPPER_SCALE + lower) / FRACTION_SCALE)
end

--[[
    The FNV-1a hash of a stream's 32-bit words from the byte offset from up
    to the offset to, which sit a whole number of words apart
--]]

function Bits.fnv(stream: buffer, from: number, to: number): number
	local digest: number = FNV_OFFSET
	for offset: number = from, to - WORD_BYTES, WORD_BYTES do
		digest = bit32.bxor(digest, buffer.readu32(stream, offset))
		digest = (bit32.lshift(digest, FNV_SHIFT) + digest * FNV_LOW) % WORD
	end

	return digest
end

return Bits
