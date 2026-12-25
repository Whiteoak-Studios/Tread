--[[
    A missing or invalid record after a valid run leaves identical
    partial output. Other sections' validation still runs before copying.
--]]

--!strict
local WriterCheck = require("../../Trials/WriterCheck")

local STRIDE: number = 16
local HEADER: number = 9

return function (): (boolean, string?)
	local fixture = WriterCheck()
	local block: any = fixture.Block.new()
	block.recordData = buffer.create(STRIDE * 2)
	buffer.fill(block.recordData, 0, 0x31)
	block.records, block.recordCount = { 0, STRIDE }, 3

	for _, bad: number in { STRIDE * 2, -1, STRIDE + 1, 500 } do
		block.records[3] = bad
		local output: string = fixture.compare(block, "out of bounds")
		assert(string.sub(output, HEADER + 1, HEADER + 2 * STRIDE) == buffer.tostring(block.recordData))
	end

	-- A missing offset uses buffer.copy's optional source offset of zero.
	block.records[3] = nil
	fixture.compare(block, HEADER + 3 * STRIDE)
	block.records[1] = nil
	fixture.compare(block, HEADER + 3 * STRIDE)
	block.records[1] = false
	fixture.compare(block, "number expected")

	block.records, block.recordCount = { 0, STRIDE }, 2
	block.changeCount, block.changeData = 1, buffer.create(4)
	block.changeOffsets, block.changeLengths = { 0 }, { 5 }
	fixture.compare(block, "doesn't fill the 4 B")
	block.changeCount = 0

	block.revealCount = 1
	block.reveals[1] = { kind = "Npc", slot = 1, generation = 0, pastCount = 1 }
	fixture.compare(block, "Only a Player")
	block.reveals[1].kind = "Player"
	fixture.compare(block, "names no such place")
	block.reveals[1].pastCount = 8
	fixture.compare(block, "0 to 7 past records")
	block.revealCount = 0

	block.lookCount = 1
	block.looks[1] = { look = true, lookLength = 65 }
	fixture.compare(block, "look is 0 to 64")
	block.looks[1] = { held = true, heldLength = 17 }
	fixture.compare(block, "held item is 0 to 16")

	return true, nil
end
