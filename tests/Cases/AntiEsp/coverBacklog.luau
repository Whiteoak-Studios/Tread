-- A burst of edits cannot send the cursor back to pair one or bypass the slice deadline.

--!strict
local Environment = require("../../Environment")

local COUNT: number = 33
local PAIRS: number = COUNT * (COUNT - 1)
local BATCH: number = 512
local EDITS: number = 12

return function (): (boolean, string?)
	local Harness: any = Environment.load("tests/Fixtures/AntiEsp/Harness.luau")
	local clock: any = Harness.clock()
	local h: any = Harness.new(function (_: any, settings: any)
		settings.antiEsp.nearRadius = 1
	end, clock.read)
	local anti: any = Harness.AntiEsp
	local slots: { number } = {}
	local viewers: { any } = {}
	for index: number = 1, COUNT do
		slots[index], viewers[index] = h:player(tostring(index), vector.create(index * 5, 0, 0))
	end
	local function clear(): number
		local seen: number = 0
		for index: number, viewer: any in viewers do
			for other: number, slot: number in slots do
				if index ~= other and not anti.isHidden(viewer, slot) then
					seen += 1
				end
			end
		end
		return seen
	end

	h.wall = Harness.solid
	assert(clear() == 0)
	h:sliceOn(clock, 0)
	assert(#h.rays == PAIRS * 6 and clear() == 0)

	h.wall = Harness.open
	anti.useWhole(true)
	for _ = 1, EDITS do
		anti.occlusionChanged(nil, nil)
		-- Cut the slice after a partial edit scan. Every schedule and cast must still respect the deadline.
		h:sliceOn(clock, 0, 4)
		assert(#h.rays == 0 and clear() == 0)
	end

	local first: number = 0
	for slice: number = 1, 3 do
		anti.occlusionChanged(nil, nil)
		h:sliceOn(clock, 0)
		local visible: number = clear()
		if slice == 1 then
			first = visible
			assert(first > 0 and first < PAIRS and first <= BATCH + EDITS * 32)
		end
		assert(visible >= math.min(slice * BATCH, PAIRS))
	end
	assert(clear() == PAIRS)
	local _, _, fails: number = anti.counts()
	assert(fails == 0)
	return true, nil
end
