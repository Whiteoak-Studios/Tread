--[[
    A fixed field of viewers and targets on opposite slopes. Every pair
    has terrain cover and every worker row must withhold every target,
    including on the near retest
--]]

--!strict
local Environment = require("../../Environment")
local Ridge = require("../../Fixtures/AntiEsp/Ridge")

local HARNESS: string = "tests/Fixtures/AntiEsp/Harness.luau"
local SIDE: number = 32 -- Players on each slope
local FLOOR: number = 1000
local BITS: number = 8
local RAYS: number = 6
local PASSES: number = 2

return function (): (boolean, string?)
	local Harness: any = Environment.load(HARNESS)
	local anti: any = Harness.AntiEsp
	local rig: any = Harness.new(function (_: any, settings: any)
		settings.antiEsp.include = {}
		settings.antiEsp.terrainBlocked = Ridge.blocked
	end, Harness.clock().read)

	local viewers: { any } = {}
	local slots: { number } = {}
	for index: number = 1, SIDE * 2 do
		local x: number = index <= SIDE and -6 or 6
		local z: number = -4 * ((index - 1) % SIDE)
		local slot: number, viewer: any = rig:player(`Player{index}`, vector.create(x, FLOOR, z))
		slots[index], viewers[index] = slot, viewer
	end

	local bytes: number = buffer.len(anti.answers(viewers).visible) / #viewers
	for step: number = 0, PASSES do
		local visible: buffer = anti.answers(viewers).visible
		for index: number, viewer: any in viewers do
			local offset: number = index <= SIDE and SIDE or 0
			for other: number = 1, SIDE do
				local target: number = slots[other + offset]
				local at: number = (index - 1) * bytes + target // BITS
				local shown: boolean = bit32.btest(buffer.readu8(visible, at), bit32.lshift(1, target % BITS))
				assert(not shown and anti.isHidden(viewer, target))
			end
		end

		if step < PASSES then
			rig:slice(step / rig.shared.rates.simulation)
		end
	end

	local tests: number, hidden: number, opens: number = anti.counts()
	local calls: number, hits: number, failures: number = anti.terrain()
	assert(tests == 2 * SIDE * SIDE * PASSES and hidden == tests and opens == 0)
	assert(calls == RAYS * tests and hits == calls and failures == 0 and anti.rays() == 0)

	return true, nil
end
