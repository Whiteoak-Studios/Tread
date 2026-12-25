--[[
    Compares a package write with all three in-memory writes, including
    the destination's untouched bytes and any partial write on failure.
--]]

--!strict
local Environment = require("../Environment")
local Writers = require("./Writers")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local DEFAULT_CAPACITY: number = 1024
local SENTINEL: number = 0xDB

type Writer = (block: any, data: buffer, bound: number?) -> number
type Parameters = {
	capacity: number?,
	bound: number?,
	alias: boolean?,
}
type Comparison = (block: any, expected: number | string, parameters: Parameters?) -> string
type Fixture = {
	Block: any,
	Change: any,
	Record: any,
	compare: Comparison,
}

--[[
    Recreate an alias for each write, so any overwritten source bytes
    cannot influence the next comparison. Ignore only differing line
    numbers in exceptions raised from substituted loops.
--]]

local function attempt(write: Writer, block: any, options: Parameters): (number | string, string)
	local input: any = table.clone(block)
	local data: buffer = buffer.create(options.capacity or DEFAULT_CAPACITY)
	buffer.fill(data, 0, SENTINEL)

	if options.alias then
		buffer.copy(data, 0, block.recordData)
		input.recordData = data
	end

	local before: string = buffer.tostring(data)
	local ok: boolean, result: any = pcall(write, input, data, options.bound)
	local written: string = buffer.tostring(data)
	if ok then
		assert(string.sub(written, result + 1) == string.sub(before, result + 1), "Wrote past returned length")
		return result, written
	end

	return string.gsub(tostring(result), "^.-:%d+: ", ""), written
end

return function (): Fixture
	local globals: any = Environment.load(GLOBALS)
	local codec: any = globals.game:GetService("ReplicatedStorage").Packages.Tread.Codec
	local Block: any = globals.require(codec.Block)
	local trials: { [string]: Writer } = {}
	for _, mode: string in { "current", "locals", "merged" } do
		trials[mode] = Writers(globals, mode)
	end

	local function compare(block: any, expected: number | string, parameters: Parameters?): string
		local options: Parameters = parameters or {}
		local reference: number | string, bytes: string = attempt(Block.write, block, options)
		if type(expected) == "number" then
			assert(reference == expected, `Package returned {reference}, expected {expected} bytes`)
		else
			assert(
				type(reference) == "string" and string.find(reference, expected, 1, true),
				`Expected {expected}, got {reference}`
			)
		end

		for mode: string, write: Writer in trials do
			local result: number | string, output: string = attempt(write, block, options)
			assert(result == reference, `{mode} returned {result}, package returned {reference}`)
			assert(output == bytes, `{mode} wrote different bytes`)
		end

		return bytes
	end

	return {
		Block = Block,
		Change = globals.require(codec.Change),
		Record = globals.require(codec.Record),
		compare = compare,
	}
end
