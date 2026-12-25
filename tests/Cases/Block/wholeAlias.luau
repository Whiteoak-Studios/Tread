--[[
    Overlapping source and destination buffers retain each earlier
    write's effect on later reads, even across adjacent offsets.
--]]

--!strict
local WriterCheck = require("../../Trials/WriterCheck")

local HEADER: number = 9
local STRIDE: number = 16
local CAPACITY: number = 256

return function (): (boolean, string?)
	local fixture = WriterCheck()
	local block: any = fixture.Block.new()
	local source: buffer = buffer.create(CAPACITY)
	for index: number = 0, CAPACITY - 1 do
		buffer.writeu8(source, index, index)
	end

	block.recordData = source
	for _, offsets: { number } in { { 0, 16, 32, 48 }, { 32, 16, 16, 32 }, { 5, 21, 37 }, { 64, 80, 96, 0 } } do
		block.records, block.recordCount = offsets, #offsets
		local length: number = HEADER + STRIDE * #offsets
		local output: string = fixture.compare(block, length, { alias = true, capacity = CAPACITY })

		if offsets[1] == 0 then
			local snapshot: buffer = buffer.create(CAPACITY)
			buffer.copy(snapshot, 0, source)
			buffer.fill(snapshot, 0, 0, HEADER)
			buffer.writeu8(snapshot, HEADER - 1, #offsets)
			buffer.copy(snapshot, HEADER, snapshot, 0, #offsets * STRIDE)
			assert(output ~= buffer.tostring(snapshot), "The overlapping control failed to distinguish a single copy")
		end
	end

	return true, nil
end
