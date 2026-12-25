--[[
    A watched stream crosses a complete generation cycle in order. A
    replacement gets its own reveal next to a moving neighbor's change,
    and a hidden slot appears only on the separate moderator stream.
--]]

--!strict
local Environment = require("../../Environment")
local Workers = require("../../Fixtures/Relay/Layouts/Workers")

local CONSTANTS: string = "src/Constants.luau"
local HARNESS: string = "tests/Fixtures/Relay/Harness.luau"
local WORKERS: number = 2
local FIRST_REUSE: number = 1
local STEP: vector = vector.create(0.25, 0, 0)

local function trial(workers: number?)
	local constants: any = Environment.load(CONSTANTS)
	local Harness: any = workers and Workers.harness() or Environment.load(HARNESS)
	local harness: any = Harness.new(nil, nil, workers)
	local slots: any = Harness.Slots
	local client: any = harness:viewer("Target")
	local watcher: any = harness:viewer("Moderator")
	local moving: number = harness:spawn("Player", vector.create(8, 0, 0))
	local gap: number = harness:spawn("Player", vector.create(10, 0, 0))
	local changed: number = harness:spawn("Player", vector.create(12, 0, 0))
	local first: number = slots.get(changed)
	harness:hide(client, gap, true)
	harness:watch(watcher, client)
	harness:run()

	for _ = 1, constants.SLOTS - slots.count("Player") do
		slots.take("Player")
	end

	for life: number = FIRST_REUSE, constants.GENERATIONS do
		local position: vector = vector.create(12, 0, life)
		harness:despawn(changed)
		assert(harness:spawn("Player", position) == changed)
		harness.states[moving].position += STEP
		harness:run()

		for _, viewer: any in { client, watcher } do
			local seen: any = viewer.seen
			local reveal: any = Harness.find(seen.reveals, changed)
			local record: any = Harness.find(seen.records, changed)
			local generation: number = (first + life) % constants.GENERATIONS
			assert(reveal and reveal.generation == generation)
			assert(record and record.generation == generation and record.position == position)
			assert(not Harness.find(seen.changes, changed))
			assert(Harness.find(seen.changes, moving))
			assert(not Harness.find(seen.records, gap) and not Harness.find(seen.reveals, gap))
			assert(#seen.records == 2)
		end

		assert(table.concat(client.seen.raws) == table.concat(watcher.seen.raws))
		assert(#client.seen.withheld == 0)
		assert(Harness.find(Harness.withheld(watcher), gap))
	end
end

return function (): (boolean, string?)
	trial(nil)
	trial(WORKERS)

	return true, nil
end
