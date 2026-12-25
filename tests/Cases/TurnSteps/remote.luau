--[[
    Only records at or before the draw count. A skipped set of
    confirmed records keeps every reversal, a repeated draw adds none
    and an expired ring seeds at the newest record.
--]]

--!strict
local TurnRig = require("../../Trials/TurnRig")

local SLOT: number = 7
local RING: number = 8
local TICK_BYTES: number = 8

return function (): (boolean, string | nil)
	local test: any = TurnRig.new(TurnRig.pair())
	local rigs: any = test.rigs
	local state: any = test.checkout(SLOT)
	local limits: any = { lean = 30, headCone = 60 }
	local ticks: buffer = buffer.create(RING * TICK_BYTES)
	local stride: number = test.Constants.RECORD_BYTES
	local records: buffer = buffer.create(RING * stride)
	local record: any = test.Record.new()
	local newest: number = 0
	record.slot = SLOT

	local function append(degrees: number)
		local index: number = newest % RING
		newest += 1
		buffer.writef64(ticks, index * TICK_BYTES, newest)
		record.yaw = math.rad(degrees)
		record.word = test.StateWord.pack(state)
		test.Record.write(record, records, index * stride, limits)
	end

	local function draw(at: number)
		local head: number = (newest - 1) % RING
		rigs:pose(SLOT, state, 1, 0)
		test.Steps.window(rigs, SLOT, state, ticks, records, 0, head, math.min(newest, RING), at, limits)
		rigs:frame()
	end

	append(0)
	append(45)
	append(90)
	append(0)
	draw(1)
	local steps: any = rigs._slots[SLOT].animated.steps
	local entry: any = rigs._slots[SLOT]
	state.facing = math.pi
	draw(1.99)
	TurnRig.check(entry, 0, 180)
	assert(not steps.active and steps.tick == 1, "A future record or rendered facing counted")
	draw(4)
	TurnRig.check(entry, 0, 180)
	assert(steps.active == steps.left and #steps.waiting == 3, "The skipped reversal lost steps")
	assert(steps.waiting[1] and not steps.waiting[2] and not steps.waiting[3], "The skipped reversal changed order")
	steps.left.TimePosition = 0.5
	for future: number = 5, 8 do
		state.facing += math.rad(80)
		draw(future)
		TurnRig.check(entry, 22.5, math.deg(state.facing))
	end
	assert(steps.tick == 4 and #steps.waiting == 3 and steps.overflow == 0, "Repeated extrapolation added turn debt")

	append(0)
	draw(5)
	assert(#steps.waiting == 3 and steps.remainder == 0, "A correction for extrapolation generated a crossing")
	state.epoch += 1
	append(180)
	draw(6)
	TurnRig.check(entry, 180, math.deg(state.facing))
	assert(not steps.active and steps.tick == 6 and #steps.waiting == 0, "A teleport retained turn state")
	append(135)
	draw(7)
	TurnRig.check(entry, 180, math.deg(state.facing))
	steps.right.TimePosition = 0.5
	draw(7)
	TurnRig.check(entry, 157.5, math.deg(state.facing))
	assert(steps.active == steps.right, "The confirmed right step was lost")
	draw(6)
	TurnRig.check(entry, 180, math.deg(state.facing))
	assert(not steps.active and steps.tick == 6, "A backward render retained turn state")

	for index: number = 1, RING + 1 do
		append(45 * index)
	end
	draw(newest)
	assert(not steps.active and steps.tick == newest, "A lost ring window created synthetic steps")
	append(135)
	draw(newest)
	assert(steps.active == steps.left and #steps.waiting == 1, "A wrapped ring lost the first confirmed interval")

	record.position = vector.create(1, 0, 0)
	append(225)
	draw(newest)
	assert(not steps.active and #steps.waiting == 0, "A displacement created an idle turn")
	state.mode = "Air"
	append(270)
	state.mode = "Ground"
	append(315)
	draw(newest)
	assert(not steps.active and steps.tick == newest, "An intervening airborne record failed to reset the interval")
	rigs:destroy()
	return true, nil
end
