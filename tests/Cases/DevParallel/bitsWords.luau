--[[
    The probes' generator and hash at answers worked out apart from the
    module: xorshift's first words from the seed 1, the uniform draw they
    make, FNV-1a over a span inside a stream, and refused seeds
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")

local SEED: number = 1
local WORDS: { number } = { 270369, 67634689, 2647435461 } -- Xorshift 13, 17, 5 from 1, worked by hand
-- The first word's top 27 bits, 8449, times 2^26, plus the second's top 26 bits, 1056792, over 2^53
local FRACTION: number = 567003848728 / 2 ^ 53
local LOW: number = -3
local HIGH: number = 5
local OFFSET_BASIS: number = 2166136261 -- FNV's start, the hash of no words
local ONE_WORD: number = 67918732 -- The basis with its low bit flipped, times the prime 16777619, mod 2^32
local WORD_BYTES: number = 4
local FILLER: number = 0xFFFFFFFF -- The words on either side of the span
local REFUSED: { number } = { 0, 1.5, 2 ^ 32 }

return function (): (boolean, string | nil)
	local loaded: any = Harness.load()
	local Bits: any = loaded.require(loaded.game:GetService("ServerScriptService").Server.Parallel.Bits)

	-- 1) The words from the seed, in order
	local draw: any = Bits.seeded(SEED)
	for place: number, expected: number in WORDS do
		local word: number = Bits.nextWord(draw)
		if word ~= expected then
			return false, `Word {place} from the seed {SEED} was {word}, not {expected}`
		end
	end

	-- 2) A uniform draw is the first two words' top bits as a fraction, scaled into its range
	local fraction: number = Bits.uniform(Bits.seeded(SEED), 0, 1)
	if fraction ~= FRACTION then
		return false, `The first draw from 0 to 1 was {fraction}, not {FRACTION}`
	end

	local scaled: number = Bits.uniform(Bits.seeded(SEED), LOW, HIGH)
	if scaled ~= LOW + (HIGH - LOW) * FRACTION then
		return false, `The first draw from {LOW} to {HIGH} was {scaled}, not {LOW + (HIGH - LOW) * FRACTION}`
	end

	-- 3) The hash reads only the words inside its span
	local stream: buffer = buffer.create(3 * WORD_BYTES)
	buffer.writeu32(stream, 0, FILLER)
	buffer.writeu32(stream, WORD_BYTES, 1)
	buffer.writeu32(stream, 2 * WORD_BYTES, FILLER)

	local spanned: number = Bits.fnv(stream, WORD_BYTES, 2 * WORD_BYTES)
	local empty: number = Bits.fnv(stream, WORD_BYTES, WORD_BYTES)
	if spanned ~= ONE_WORD or empty ~= OFFSET_BASIS then
		return false, `The span of the word 1 hashed to {spanned} and an empty span to {empty}`
	end

	-- 4) A seed xorshift can't start from is refused
	for _, seed: number in REFUSED do
		if pcall(Bits.seeded, seed) then
			return false, `The seed {seed} was taken`
		end
	end

	return true, nil
end
