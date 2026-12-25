--[[
    A whole section at the relay and tap limits and one entry past
    each. The exact relay fit ends in a four-byte change.
--]]

--!strict
local WriterCheck = require("../../Trials/WriterCheck")

local HEADER: number = 9
local STRIDE: number = 16
local RELAY: number = 896
local MAX_COUNT: number = 255
local TAP: number = HEADER + STRIDE * MAX_COUNT

return function (): (boolean, string?)
	local fixture = WriterCheck()
	local block: any = fixture.Block.new()
	block.recordData = buffer.create(STRIDE * (MAX_COUNT + 1))
	for index: number = 1, MAX_COUNT + 1 do
		local at: number = (index - 1) * STRIDE
		block.records[index] = at
		buffer.writeu16(block.recordData, at, index)
	end

	block.recordCount = 55
	block.hideCount, block.hides = 1, { { slot = 56, generation = 1, culled = true } }
	block.changeCount, block.changeData = 1, buffer.create(4)
	block.changeOffsets, block.changeLengths = { 0 }, { 4 }
	buffer.writeu16(block.changeData, 0, 57)
	buffer.writeu8(block.changeData, 2, 31)
	local bytes: string = fixture.compare(block, RELAY, { capacity = RELAY })
	local read: any = fixture.Block.new()
	fixture.Block.read(buffer.fromstring(bytes), read)
	assert(read.recordCount == 55 and read.changeCount == 1 and read.hideCount == 1)
	fixture.compare(block, "passes its 896 B", { capacity = RELAY - 1 })
	fixture.compare(block, "passes its 895 B", { bound = RELAY - 1 })
	block.recordCount = 56
	fixture.compare(block, "passes its 896 B")

	block.changeCount, block.hideCount = 0, 0
	block.recordCount = MAX_COUNT
	fixture.compare(block, TAP, { capacity = TAP + 29, bound = TAP })
	fixture.compare(block, "passes its", { capacity = TAP, bound = TAP - 1 })
	block.recordCount += 1
	fixture.compare(block, "at most 255", { capacity = TAP + STRIDE, bound = TAP + STRIDE })

	return true, nil
end
