--[[
    A size diagnostic on the canonical 16 B record. The test alone tries
    packing eligible records in 12 B, with no tag or block overhead, and
    checks the restored bytes beside the relay's actual change lengths
--]]

--!strict
local Environment = require("../../Environment")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local LIMITS: { lean: number, headCone: number } = { lean = 30, headCone = 60 }
local SLOT: number = 149
local SLOTS: number = 4096
local GENERATIONS: number = 16
local WHOLE: number = 16
local RESTRICTED: number = 12
local HEADER: number = 4
local FILL: number = 0xEE -- Gives an unwritten byte away
local NIBBLE: number = 16 -- The values a coordinate's last four bits hold

type Row = { name: string, fields: { [string]: any }, age: number?, change: number, eligible: boolean }

-- A change length of zero sends the whole record
local ROWS: { Row } = {
	{ name = "unchanged", fields = {}, change = 4, eligible = true },
	{ name = "yaw", fields = { yaw = 1 }, change = 6, eligible = true },
	{ name = "XZ", fields = { position = vector.create(1, 0, 1) }, change = 8, eligible = true },
	{
		name = "XYZ yaw pitch",
		fields = { position = vector.one, yaw = 1, pitch = 0.1 },
		change = 12,
		eligible = true,
	},
	{
		name = "XYZ yaw pitch sprint",
		fields = { position = vector.one, yaw = 1, pitch = 0.1, word = 32 },
		change = 14,
		eligible = false,
	},
	{ name = "lean", fields = { lean = 8 }, change = 5, eligible = false },
	{ name = "head", fields = { headYaw = 15 }, change = 0, eligible = false },
	{ name = "rider", fields = { platform = 1 }, change = 0, eligible = false },
	{ name = "high platform bits", fields = { platform = 16 }, change = 0, eligible = false },
	{ name = "high state byte", fields = { word = 256 }, change = 6, eligible = false },
	{ name = "new generation", fields = { generation = 1 }, change = 0, eligible = true },
	{ name = "expired base", fields = {}, age = 32, change = 0, eligible = true },
}

-- Only when the platform, head selector, state word and last byte are all zero can they be omitted
local function pack(data: buffer, small: buffer): boolean
	local x: number = buffer.readu8(data, 4)
	local z: number = buffer.readu8(data, 7)
	if x >= NIBBLE or z >= NIBBLE or buffer.readu16(data, 13) ~= 0 or buffer.readu8(data, 15) ~= 0 then
		return false
	end

	buffer.copy(small, 0, data, 0, 4)
	buffer.writeu8(small, 4, x + z * NIBBLE)
	buffer.copy(small, 5, data, 5, 2)
	buffer.copy(small, 7, data, 8, 5)

	return true
end

-- Restore both coordinate tops and each omitted zero, starting on an unrelated result
local function exact(data: buffer, small: buffer, restored: buffer): boolean
	buffer.fill(restored, 0, FILL)
	local tops: number = buffer.readu8(small, 4)
	buffer.copy(restored, 0, small, 0, 4)
	buffer.writeu8(restored, 4, tops % NIBBLE)
	buffer.copy(restored, 5, small, 5, 2)
	buffer.writeu8(restored, 7, tops // NIBBLE)
	buffer.copy(restored, 8, small, 7, 5)
	buffer.fill(restored, 13, 0, 3)

	return buffer.tostring(restored) == buffer.tostring(data)
end

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local tread: any = globals.game:GetService("ReplicatedStorage").Packages.Tread
	local Record: any = globals.require(tread.Codec.Record)
	local Change: any = globals.require(tread.Codec.Change)
	local Constants: any = globals.require(tread.Constants)
	if Constants.RECORD_BYTES ~= WHOLE or Constants.CHANGE_HEADER_BYTES ~= HEADER then
		return false, "The record or change header no longer matches the diagnostic's layout"
	end

	local baseline: buffer = buffer.create(WHOLE)
	local data: buffer = buffer.create(WHOLE)
	local delta: buffer = buffer.create(WHOLE)
	local restored: buffer = buffer.create(WHOLE)
	local small: buffer = buffer.create(RESTRICTED)
	local base: any = Record.new()
	base.slot = SLOT
	Record.write(base, baseline, 0, LIMITS)

	for _, row: Row in ROWS do
		local record: any = Record.new()
		record.slot = SLOT
		for field: string, value: any in row.fields do
			record[field] = value
		end

		Record.write(record, data, 0, LIMITS)
		local length: number = Change.write(data, 0, baseline, 0, row.age or 1, delta, 0)
		if length ~= row.change then
			return false, `{row.name} gave change length {length}, expected {row.change}`
		elseif length > 0 then
			buffer.fill(restored, 0, FILL)
			local read: number = Change.read(delta, 0, baseline, 0, restored, 0)
			if read ~= length or buffer.tostring(restored) ~= buffer.tostring(data) then
				return false, `{row.name} changed the canonical bytes after reading its delta`
			end
		end

		if pack(data, small) ~= row.eligible then
			return false, `{row.name} expected restricted eligibility {row.eligible}`
		elseif row.eligible and not exact(data, small, restored) then
			return false, `{row.name} lost bytes in the restricted round trip`
		end
	end

	-- Every slot, cycling through generations, positions across the play bound and both signs of pitch
	local record: any = Record.new()
	for index: number = 1, SLOTS do
		record.slot = index - 1
		record.generation = index % GENERATIONS
		record.position = vector.create(index * 4 - 8192, index % 1900 - 400, 8192 - index * 4)
		record.yaw = 0.017 * index
		record.pitch = index % 3 - 1
		Record.write(record, data, 0, LIMITS)
		if not pack(data, small) or not exact(data, small, restored) then
			return false, `The restricted round trip failed at slot {record.slot}`
		end
	end

	return true, nil
end
