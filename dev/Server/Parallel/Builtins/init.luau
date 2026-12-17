--[[
    The parity battery B2 under --!native: one run of its sections from the
    seed, each hashed over its values' f64 bits, then the timing loop, and
    each way two runs differ
--]]

--!strict
--!native
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Bits = require(ServerScriptService.Server.Parallel.Bits)
local Frames = require(ReplicatedStorage.Shared.Dev.Frames)
local Sections = require(script.Sections)
local Stream = require(script.Stream)

local SEED: number = Stream.SEED
local LOOP_STEPS: number = 2000000 -- The timing loop, which shows whether this module ran native
local LOOP_DECAY: number = 0.999999

local MILLISECONDS: number = Frames.MILLISECONDS
local F64_BYTES: number = 8
local HASH: string = "%08x"
local EXACT: string = "%.17g" -- Enough digits to tell any two f64 values apart

type Battery = Stream.Battery
type Entry = Stream.Entry

export type Section = {
	name: string,
	width: number, -- Values in each record
	records: number,
	hash: number, -- FNV-1a over the 32-bit words of the section's f64 bits
	failure: string?, -- Why it could not run, its values then zeros
}

-- Plain data, so it crosses a BindableEvent between VMs whole
export type Result = {
	sections: { Section }, -- In the battery's order
	values: number, -- Every value the battery wrote
	hash: number, -- Over the whole stream
	loopMs: number, -- The timing loop's milliseconds, reported and never compared
	loopValue: number, -- What the timing loop ended at
}

local Builtins = {}

-- The values as f64s, in order, in one buffer
local function pack(values: { number }): buffer
	local stream: buffer = buffer.create(#values * F64_BYTES)

	for index: number, value: number in values do
		buffer.writef64(stream, (index - 1) * F64_BYTES, value)
	end

	return stream
end

-- Plain arithmetic whose milliseconds show whether this module ran native, with the value it ended at
local function loop(): (number, number)
	local started: number = os.clock()
	local value: number = 0

	for step: number = 1, LOOP_STEPS do
		value = value * LOOP_DECAY + step
	end

	return (os.clock() - started) * MILLISECONDS, value
end

-- How one section ran, as a line of differences names it
local function outcome(entry: Section): string
	local failure: string? = entry.failure
	if failure then
		return `failed: {failure}`
	end

	return `ran, hash {string.format(HASH, entry.hash)}`
end

--[[
    Runs the whole battery from the seed, its two Part.CFrame sections
    writing the part handed in, then the timing loop. Nothing carries over
    from one call to the next, so every call in every VM starts alike
--]]

function Builtins.run(part: BasePart): Result
	local battery: Battery = { values = {}, entries = {}, state = SEED }
	Sections.run(battery, part)

	local stream: buffer = pack(battery.values)
	local sections: { Section } = {}
	for _, entry: Entry in battery.entries do
		table.insert(sections, {
			name = entry.name,
			width = entry.width,
			records = entry.records,
			hash = Bits.fnv(stream, entry.first * F64_BYTES, (entry.first + entry.width * entry.records) * F64_BYTES),
			failure = entry.failure,
		})
	end

	local loopMs: number, loopValue: number = loop()

	return {
		sections = sections,
		values = #battery.values,
		hash = Bits.fnv(stream, 0, #battery.values * F64_BYTES),
		loopMs = loopMs,
		loopValue = loopValue,
	}
end

--[[
    Each way theirs differs from ours, one line each: a section either side
    failed, a section's shape or hash, a section one side lacks, the
    sections' order, and the timing loop's end value. Empty when they agree,
    and the timing loop's milliseconds never count
--]]

function Builtins.differences(ours: Result, theirs: Result): { string }
	local lines: { string } = {}
	local theirSections: { [string]: Section } = {}
	for _, entry: Section in theirs.sections do
		theirSections[entry.name] = entry
	end

	local ourNames: { [string]: boolean } = {}
	for _, entry: Section in ours.sections do
		ourNames[entry.name] = true

		local other: Section? = theirSections[entry.name]
		if not other then
			table.insert(lines, `{entry.name}: missing from theirs`)
		elseif entry.failure ~= nil or other.failure ~= nil then
			table.insert(lines, `{entry.name}: ours {outcome(entry)}; theirs {outcome(other)}`)
		elseif entry.width ~= other.width or entry.records ~= other.records then
			local shape: string = `{entry.records} records of {entry.width}`
			table.insert(lines, `{entry.name}: ours {shape}, theirs {other.records} of {other.width}`)
		elseif entry.hash ~= other.hash then
			local hashes: string = `ours {string.format(HASH, entry.hash)}, theirs {string.format(HASH, other.hash)}`
			table.insert(lines, `{entry.name}: hash {hashes}`)
		end
	end

	for _, entry: Section in theirs.sections do
		if not ourNames[entry.name] then
			table.insert(lines, `{entry.name}: missing from ours`)
		end
	end

	-- With every section alike by name, a whole stream that hashes apart holds them in another order
	if #lines == 0 and ours.hash ~= theirs.hash then
		local hashes: string = `ours {string.format(HASH, ours.hash)}, theirs {string.format(HASH, theirs.hash)}`
		table.insert(lines, `section order: the whole stream hashes {hashes} with every section alike`)
	end

	if ours.loopValue ~= theirs.loopValue then
		local ends: string = `{string.format(EXACT, ours.loopValue)}, theirs {string.format(EXACT, theirs.loopValue)}`
		table.insert(lines, `timing loop: ours ended at {ends}`)
	end

	return lines
end

return Builtins
