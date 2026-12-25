--[[
    The tap layouts' byte helpers: a copy of part of a buffer, the check that
    a read stays inside its layout, and a part behind its u8 length
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Constants)

local PREFIX_BYTES: number = Constants.PREFIX_BYTES

local Bytes = {}

--[[
    A copy of length bytes of data from at
--]]

local function slice(data: buffer, at: number, length: number): buffer
	local part: buffer = buffer.create(length)
	buffer.copy(part, 0, data, at, length)

	return part
end

Bytes.slice = slice

--[[
    Errors when bytes more from offset pass a layout's length
--]]

local function within(offset: number, bytes: number, length: number, what: string)
	if offset + bytes > length then
		error(`A {what} of {length} B ends inside the part at byte {offset}`)
	end
end

Bytes.within = within

--[[
    Writes a part behind its u8 length at offset, and gives the offset
    after it
--]]

function Bytes.writePart(data: buffer, offset: number, part: buffer): number
	buffer.writeu8(data, offset, buffer.len(part))
	buffer.copy(data, offset + PREFIX_BYTES, part)

	return offset + PREFIX_BYTES + buffer.len(part)
end

--[[
    Copies the part behind the length at offset out of a snapshot, and
    gives it and the offset after it
--]]

function Bytes.readPart(data: buffer, offset: number, length: number, bound: number): (buffer, number)
	within(offset, PREFIX_BYTES, length, "snapshot")

	local bytes: number = buffer.readu8(data, offset)
	if bytes > bound then
		error(`A snapshot's part of {bytes} B passes its {bound} B`)
	end

	within(offset + PREFIX_BYTES, bytes, length, "snapshot")

	return slice(data, offset + PREFIX_BYTES, bytes), offset + PREFIX_BYTES + bytes
end

return Bytes
