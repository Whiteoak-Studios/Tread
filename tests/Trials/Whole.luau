--[[
    Two whole sections for the writer comparison. Each copies only the
    named prefix of one block's offset list and returns the byte after it.
--]]

--!strict
--!native
type Selection = {
	recordCount: number,
	recordData: buffer,
	records: { number },
}

local Whole = {}

--[[
    Binds the same pool, offsets and record size once for this block.
--]]

function Whole.locals(block: Selection, data: buffer, offset: number, stride: number): number
	local recordCount: number = block.recordCount
	local source: buffer = block.recordData
	local records: { number } = block.records

	for index: number = 1, recordCount do
		buffer.copy(data, offset, source, records[index], stride)
		offset += stride
	end

	return offset
end

--[[
    Coalesces a run only while the next selected record starts at its
    exact end. Aliased writes keep their original read-after-write order.
    Flush a valid prefix before a bad offset can raise a copy error.
--]]

function Whole.merged(block: Selection, data: buffer, offset: number, stride: number): number
	local recordCount: number = block.recordCount
	local source: buffer = block.recordData
	local records: { number } = block.records

	if source == data or recordCount < 2 or type(source) ~= "buffer" then
		for index: number = 1, recordCount do
			buffer.copy(data, offset, source, records[index], stride)
			offset += stride
		end
	else
		local last: number = buffer.len(source) - stride
		local first: number = 0
		local after: number = 0
		for index: number = 1, recordCount do
			local at: number = records[index]
			if after > first and at == after and after <= last then
				after += stride
				continue
			end

			if after > first then
				buffer.copy(data, offset, source, first, after - first)
				offset += after - first
			end

			if type(at) == "number" and at >= 0 and at <= last and at % 1 == 0 then
				first, after = at, at + stride
			else
				buffer.copy(data, offset, source, at, stride)
				offset += stride
				first, after = 0, 0
			end
		end

		if after > first then
			buffer.copy(data, offset, source, first, after - first)
			offset += after - first
		end
	end

	return offset
end

return Whole
