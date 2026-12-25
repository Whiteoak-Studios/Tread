--[[
    Hints choose the first current segment only for a matching directed
    pair, both matching lives, the same aim set and the same revision.
--]]

--!strict
local Environment = require("../../Environment")
local Adaptive = require("../../Trials/Adaptive")

local BOXES: string = "src/Server/Boxes.luau"
local SIZE: number = 6
local THIRD: number = 3

return function (): (boolean, string?)
	local trial = Adaptive.new(Environment.load(BOXES))
	local context: any =
		{ viewer = 1, viewerLife = 1, target = 2, targetLife = 1, revision = 0, aim = "Stand", custom = false }
	local origins: { vector } = table.create(SIZE, vector.zero)
	local ends: { vector } = {}
	for index: number = 1, SIZE do
		ends[index] = vector.create(20, index, 0)
	end

	local function check(first: number, clear: number, count: number)
		local order: { number } = {}
		local function query(origin: vector, direction: vector, inspect: boolean): boolean
			local index: number = (origin + direction).y
			assert(origins[index] == origin and ends[index] == origin + direction)
			assert(not table.find(order, index) and not inspect)
			table.insert(order, index)
			return index ~= clear
		end
		local open: boolean?, metrics = trial:test("hint", context, origins, ends, count, query)
		assert(open == (clear > 0) and metrics.first == first and order[1] == first)
		assert(metrics.casts == #order and metrics.clear == clear and metrics.proofs == 0)
		if clear == 0 then
			assert(#order == count)
		end
	end

	check(1, THIRD, SIZE)
	origins[THIRD] = vector.create(2, 1, -1)
	ends[THIRD] = vector.create(22, THIRD, 1)
	check(THIRD, THIRD, SIZE)
	context.viewer, context.target = 2, 1
	check(1, 5, SIZE)
	context.viewer, context.target = 1, 2
	check(THIRD, 5, SIZE)
	check(5, 0, SIZE)
	check(1, THIRD, SIZE)
	context.viewerLife += 16
	check(1, THIRD, SIZE)
	context.targetLife += 16
	check(1, THIRD, SIZE)
	context.revision += 1
	check(1, THIRD, SIZE)
	context.aim = "Swim"
	check(1, THIRD, SIZE)
	check(1, THIRD, 3)
	context.aim = "Sleeper"
	check(1, THIRD, 3)
	check(THIRD, 0, 3)

	return true, nil
end
