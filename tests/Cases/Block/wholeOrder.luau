--[[
    Every ordered selection of up to four offsets from two separated
    runs and an unaligned one, including repeats and unused pooled tails.
--]]

--!strict
local WriterCheck = require("../../Trials/WriterCheck")

local OFFSETS: { number } = { 0, 16, 32, 64, 80, 7, 23 }
local DEPTH: number = 4
local HEADER: number = 9
local STRIDE: number = 16

return function (): (boolean, string?)
	local fixture = WriterCheck()
	local block: any = fixture.Block.new()
	local source: buffer = buffer.create(96)
	for at: number = 0, buffer.len(source) - 1 do
		buffer.writeu8(source, at, at + 1)
	end

	block.recordData = source
	block.sequence, block.tick = 65535, 0
	local original: string = buffer.tostring(source)
	local selections: number = 0

	local function visit(count: number, payload: string)
		block.recordCount = count
		block.records[count + 1] = 4096
		local length: number = HEADER + count * STRIDE
		local bytes: string = fixture.compare(block, length)
		assert(string.sub(bytes, HEADER + 1, length) == payload, "Wrong record selection or order")
		assert(string.byte(bytes, HEADER) == count and buffer.tostring(source) == original)
		selections += 1

		if count < DEPTH then
			for _, at: number in OFFSETS do
				block.records[count + 1] = at
				visit(count + 1, payload .. string.sub(original, at + 1, at + STRIDE))
			end
		end
	end

	visit(0, "")
	assert(selections == 2801)

	return true, nil
end
