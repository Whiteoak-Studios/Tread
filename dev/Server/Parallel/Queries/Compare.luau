--[[
    The step-in-parallel probe's comparisons: two runs' results of one plan,
    or two runs' overlap answers, compared value by value in their bits and
    tallied, the first difference written out
--]]

--!strict
--!native
local Layout = require(script.Parent.Layout)
local Types = require(script.Parent.Parent.Config.Types.Queries)

local F64_BYTES: number = Layout.VALUE_BYTES
local PLAN_WIDTH: number = Layout.PLAN_WIDTH
local RESULT_WIDTH: number = Layout.RESULT_WIDTH
local OVERLAP_WIDTH: number = Layout.OVERLAP_WIDTH
local MISSED: number = Layout.MISSED
local FOUND: number = Layout.FOUND
local RESULT_FIELDS: { string } = Layout.RESULT_FIELDS
local HIGH_WORD: number = 4 -- The offset of an f64's sign, exponent and top mantissa bits
local MAGNITUDE: number = 0x7FFFFFFF -- An f64's high word without its sign bit
local HEX: string = "%08x%08x" -- An f64's bits, high word first, which interpolation cannot zero-pad

type Tally = Types.Tally
type OverlapTally = Types.OverlapTally

local Compare = {}

-- Whether the f64s at one byte offset of two streams differ in any bit
local function differs(ours: buffer, theirs: buffer, at: number): boolean
	return buffer.readu32(ours, at) ~= buffer.readu32(theirs, at)
		or buffer.readu32(ours, at + HIGH_WORD) ~= buffer.readu32(theirs, at + HIGH_WORD)
end

-- Whether both f64s there are a zero, so they can differ only in its sign
local function zeros(ours: buffer, theirs: buffer, at: number): boolean
	return bit32.band(buffer.readu32(ours, at + HIGH_WORD), MAGNITUDE) == 0
		and buffer.readu32(ours, at) == 0
		and bit32.band(buffer.readu32(theirs, at + HIGH_WORD), MAGNITUDE) == 0
		and buffer.readu32(theirs, at) == 0
end

-- The bits of the f64 at a byte offset, written out in hex
local function bits(stream: buffer, at: number): string
	return string.format(HEX, buffer.readu32(stream, at + HIGH_WORD), buffer.readu32(stream, at))
end

--[[
    Two runs' results of one plan compared value by value in their bits, a
    tally a kind in Layout.KINDS order. A query either side's results
    don't hold counts as differing and is never read
--]]

function Compare.compare(plan: buffer, ours: buffer, theirs: buffer): { Tally }
	local tallies: { Tally } = {}
	for _, kind: string in Layout.KINDS do
		table.insert(tallies, { kind = kind, queries = 0, differing = 0, signOnly = 0, missing = 0, hits = 0 })
	end

	local queries: number = Layout.held(plan, PLAN_WIDTH)
	local oursHeld: number = Layout.held(ours, RESULT_WIDTH)
	local theirsHeld: number = Layout.held(theirs, RESULT_WIDTH)

	for query: number = 0, queries - 1 do
		local kind: number = buffer.readf64(plan, query * PLAN_WIDTH * F64_BYTES)
		local tally: Tally? = tallies[kind]
		if not tally then
			error(`Plan query {query + 1} holds kind {kind}, which no cast has`)
		end

		tally.queries += 1

		local at: number = query * RESULT_WIDTH * F64_BYTES
		if query < oursHeld and buffer.readf64(ours, at) ~= MISSED then
			tally.hits += 1
		end

		if query >= oursHeld or query >= theirsHeld then
			tally.missing += 1
			tally.differing += 1

			if not tally.first then
				local sides: string = `ours holds {oursHeld} results and theirs {theirsHeld}`
				tally.first = `query {tally.queries}: {sides}, of {queries} queries`
			end

			continue
		end

		local found: boolean = false
		local valued: boolean = false
		for field: number = 0, RESULT_WIDTH - 1 do
			local place: number = at + field * F64_BYTES
			if differs(ours, theirs, place) then
				if not tally.first then
					local name: string = RESULT_FIELDS[field + 1]
					tally.first = `query {tally.queries} {name}: ours {bits(ours, place)}, theirs {bits(theirs, place)}`
				end

				found = true
				valued = valued or not zeros(ours, theirs, place)
			end
		end

		if found then
			tally.differing += 1

			if not valued then
				tally.signOnly += 1
			end
		end
	end

	return tallies
end

--[[
    Two runs' overlap answers compared box by box in their bits. A box
    either side doesn't hold counts as differing and is never read
--]]

function Compare.compareOverlaps(ours: buffer, theirs: buffer): OverlapTally
	local oursHeld: number = Layout.held(ours, OVERLAP_WIDTH)
	local theirsHeld: number = Layout.held(theirs, OVERLAP_WIDTH)
	local tally: OverlapTally = { boxes = math.max(oursHeld, theirsHeld), differing = 0, overlapping = 0, missing = 0 }

	for box: number = 0, tally.boxes - 1 do
		local at: number = box * OVERLAP_WIDTH * F64_BYTES
		if box < oursHeld and buffer.readf64(ours, at) == FOUND then
			tally.overlapping += 1
		end

		if box >= oursHeld or box >= theirsHeld then
			tally.missing += 1
			tally.differing += 1

			if not tally.first then
				tally.first = `box {box + 1}: ours holds {oursHeld} answers and theirs {theirsHeld}`
			end

			continue
		end

		if differs(ours, theirs, at) then
			tally.differing += 1

			if not tally.first then
				tally.first = `box {box + 1}: ours {bits(ours, at)}, theirs {bits(theirs, at)}`
			end
		end
	end

	return tally
end

return Compare
