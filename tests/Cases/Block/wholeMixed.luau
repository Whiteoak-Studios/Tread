--[[
    A reveal with history, a hide, a restyle, a footstep, two whole
    runs and changes built against distinct acknowledged baseline ages.
--]]

--!strict
local WriterCheck = require("../../Trials/WriterCheck")
local Game = require("../../Fixtures/Codec/Game")
local roblox: any = require("@lune/roblox")

local STRIDE: number = 16
local PAST: number = 17
local BASES: { number } = { 31, 1, 7 }
local LENGTHS: { number } = { 4, 6, 16 }
local CHANGE_AT: { number } = { 48, 0, 16 }

return function (): (boolean, string?)
	local fixture = WriterCheck()
	local block: any = fixture.Block.new()
	local Record: any = fixture.Record
	local Change: any = fixture.Change
	local record: any = Record.new()
	local pool: buffer = buffer.create(8 * STRIDE)
	local bases: buffer = buffer.create(3 * STRIDE)

	block.sequence, block.tick = 0, 65535
	block.recordData = pool
	block.records, block.recordCount = { 0, 16, 48, 64, 80 }, 4
	for index: number = 1, 8 do
		record.slot, record.generation = index, 15
		record.position = vector.create(index, 1, index)
		Record.write(record, pool, (index - 1) * STRIDE, Game.limits)
	end

	block.revealCount = 1
	block.reveals[1] = { kind = "Player", slot = 1, generation = 15, pastCount = 1, pastAt = 0 }
	block.pastData = buffer.create(PAST)
	buffer.writeu8(block.pastData, 0, 2)
	buffer.copy(block.pastData, 1, pool, 0, STRIDE)
	block.hideCount, block.hides = 1, { { slot = 3, generation = 15, culled = true } }
	block.lookCount = 1
	block.looks[1] = {
		slot = 2,
		generation = 15,
		look = true,
		held = true,
		lookLength = 3,
		heldLength = 1,
		lookData = buffer.fromstring("hat"),
		heldData = buffer.fromstring("x"),
		lookAt = 0,
		heldAt = 0,
	}

	block.footstepCount, block.footsteps = 1, { 0 }
	block.footstepData = buffer.create(10)
	local step = { kind = "Walk", at = vector.zero, material = roblox.Enum.Material.Grass }
	fixture.Block.writeFootstep(step, block.footstepData, 0)

	block.changeData, block.changeCount = buffer.create(64), #BASES
	for index: number, age: number in BASES do
		local at: number = (index + 4) * STRIDE
		local baseAt: number = (index - 1) * STRIDE
		buffer.copy(bases, baseAt, pool, at, STRIDE)
		if index == 2 then
			buffer.writeu16(pool, at + 10, 12345)
		elseif index == 3 then
			for _, byte: number in { 2, 5, 9, 10, 12, 13, 15 } do
				buffer.writeu8(pool, at + byte, bit32.bxor(buffer.readu8(pool, at + byte), 1))
			end
		end

		local bytes: number = Change.write(pool, at, bases, baseAt, age, block.changeData, CHANGE_AT[index])
		assert(bytes == LENGTHS[index])
		block.changeOffsets[index], block.changeLengths[index] = CHANGE_AT[index], bytes
	end

	local size: number = 9 + 3 + PAST + 3 + 9 + 10 + 4 * STRIDE + 4 + 6 + 16
	local output: string = fixture.compare(block, size)
	local exact: buffer = buffer.fromstring(string.sub(output, 1, size))
	local read: any = fixture.Block.new()
	fixture.Block.read(exact, read)
	assert(read.recordCount == 4 and read.changeCount == #BASES and read.reveals[1].pastCount == 1)
	for index: number, age: number in BASES do
		local changeAt: number = read.changeOffsets[index]
		assert(read.changeLengths[index] == LENGTHS[index] and buffer.readu8(exact, changeAt + 2) == age)
		local current: buffer = buffer.create(STRIDE)
		Change.read(exact, changeAt, bases, (index - 1) * STRIDE, current, 0)
		assert(buffer.tostring(current) == buffer.readstring(pool, (index + 4) * STRIDE, STRIDE))
	end

	return true, nil
end
