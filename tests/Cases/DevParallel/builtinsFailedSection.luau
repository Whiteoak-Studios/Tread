--[[
    The B2 battery on a part that refuses its CFrame: the two sections that
    write it fail with the refusal, each its zeros hashed over its own f64
    span, and every section before them runs as it does on a real part
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Harness = require("../../Fixtures/DevServer/Harness")

local FAILING: { string } = { "Part.CFrame written", "Part.CFrame written skewed" } -- The sections that write the part
local REFUSAL: string = "this part refuses its CFrame"
local OFFSET_BASIS: number = 2166136261 -- FNV-1a's start
local FNV_SHIFT: number = 24 -- The FNV prime is 2^24 + 403, multiplied in two exact parts
local FNV_LOW: number = 403
local WORD: number = 4294967296 -- 2^32
local WORDS_PER_VALUE: number = 2 -- The 32-bit words of one f64

-- FNV-1a over that many zero words, each word's xor leaving the digest as it was
local function zeros(words: number): number
	local digest: number = OFFSET_BASIS
	for _ = 1, words do
		digest = (bit32.lshift(digest, FNV_SHIFT) + digest * FNV_LOW) % WORD
	end

	return digest
end

-- A stand-in part whose every write throws, as a part refusing the battery's write would
local function refusing(): any
	return setmetatable({}, {
		__newindex = function ()
			error(REFUSAL)
		end,
	})
end

return function (): (boolean, string | nil)
	local loaded: any = Harness.load()
	local Builtins: any = loaded.require(loaded.game:GetService("ServerScriptService").Server.Parallel.Builtins)
	local real: any = Builtins.run(roblox.Instance.new("Part"))
	local refused: any = Builtins.run(refusing())

	-- 1) The same sections, and the zeros keep every value's place in the stream
	if #refused.sections ~= #real.sections or refused.values ~= real.values then
		local shape: string = `{#refused.sections} sections of {refused.values} values`
		return false, `The refused run gave {shape}, a real part {#real.sections} of {real.values}`
	end

	for index: number, entry: any in refused.sections do
		local other: any = real.sections[index]

		-- 2) A section that writes the part fails with the refusal, its zeros hashed over its own span
		if table.find(FAILING, entry.name) then
			local failure: string = tostring(entry.failure)
			if entry.failure == nil or string.find(failure, REFUSAL, 1, true) == nil then
				return false, `{entry.name} gave the failure {failure}, which does not name "{REFUSAL}"`
			end

			local expected: number = zeros(entry.width * entry.records * WORDS_PER_VALUE)
			if entry.hash ~= expected then
				return false, `{entry.name} hashed to {entry.hash}, not {expected}, FNV-1a over its zeros`
			end

		-- 3) Every other section runs as on a real part
		elseif entry.failure ~= nil or entry.name ~= other.name or entry.hash ~= other.hash then
			local gave: string = `{entry.name} with hash {entry.hash} and failure {tostring(entry.failure)}`
			return false, `Section {index} gave {gave}, where a real part gives {other.name} with {other.hash}`
		end
	end

	return true, nil
end
