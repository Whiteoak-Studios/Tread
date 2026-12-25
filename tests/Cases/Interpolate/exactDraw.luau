--[[
    A pose between two samples draws its velocity and its facing exactly as
    the sample's float operations give them in their order, short of the
    turn's wrap and past it
--]]

--!strict
local Viewer = require("../../Fixtures/Interpolate/Viewer")

local OLDER: number = 100 -- The older sample's relay tick
local NEWER: number = 103 -- The newer's, three ticks on, so the rate over the span is no exact number
local TICK_BYTES: number = 8 -- Each sample's relay tick, an f64
local HEAD: number = 1 -- The newer sample's index, the window's newest
local COUNT: number = 2

-- Places on the record's quantum whose move over the span takes other low bits when its products are reordered
local FROM: vector = vector.create(12.859375, 0.8125, -18.421875)
local TO: vector = vector.create(23.953125, 3.25, -27.03125)
local FROM_YAW: number = math.rad(350)
local TO_YAW: number = math.rad(10)

-- Render times short of the turn's wrap and past it
local TIMES: { number } = { 100.7, 102.2 }

return function (): (boolean, string | nil)
	local viewer: any = Viewer.new()
	local Interpolate: any = viewer.Interpolate
	local Record: any = viewer.Record
	local Sequence: any = viewer.Sequence
	local State: any = viewer.State
	local bytes: number = viewer.Constants.RECORD_BYTES
	local steps: number = viewer.Constants.YAW_SCALE
	local turn: number = viewer.Constants.ANGLE_STEPS
	local rate: number = viewer.rates.relay

	local ticks: buffer = buffer.create(COUNT * TICK_BYTES)
	local records: buffer = buffer.create(COUNT * bytes)

	-- One sample at its index, and the record the sample reads back from it
	local function write(index: number, tick: number, position: vector, yaw: number): any
		local record: any = Record.new()
		record.position = position
		record.yaw = yaw
		Record.write(record, records, index * bytes, viewer.limits)
		buffer.writef64(ticks, index * TICK_BYTES, tick)

		local read: any = Record.new()
		Record.read(records, index * bytes, read, viewer.limits)

		return read
	end

	local older: any = write(0, OLDER, FROM, FROM_YAW)
	local newer: any = write(HEAD, NEWER, TO, TO_YAW)
	if older.position ~= FROM or newer.position ~= TO then
		return false, `The records read back at {older.position} and {newer.position}, off the quantum`
	end

	for _, at: number in TIMES do
		local state: any = State.new()
		local shown: boolean = Interpolate.sample(ticks, records, 0, HEAD, COUNT, at, state)

		-- The sample's operations in its order: the share of the span, the yaw in steps on the shortest arc, Math.lerp's
		-- a + (b - a) * t, the wrap into one turn back in radians, and the move times the rate over the span
		local span: number = NEWER - OLDER
		local t: number = (at - (NEWER - span)) / span
		local olderYaw: number = older.yaw * steps
		local newerYaw: number = olderYaw + Sequence.difference(newer.yaw * steps, olderYaw)
		local yaw: number = olderYaw + (newerYaw - olderYaw) * t
		local facing: number = (yaw % turn) / steps
		local velocity: vector = (newer.position - older.position) * (rate / span)

		if not shown then
			return false, `At {at} the sample drew nothing between its two records`
		elseif state.facing ~= facing then
			return false,
				`At {at} the sample faced {string.format("%.17g", state.facing)}, not {string.format("%.17g", facing)}`
		elseif state.velocity ~= velocity then
			local moved: vector = state.velocity
			local got: string = string.format("%.17g, %.17g, %.17g", moved.x, moved.y, moved.z)
			local want: string = string.format("%.17g, %.17g, %.17g", velocity.x, velocity.y, velocity.z)
			return false, `At {at} the sample moved at {got}, not {want}`
		end
	end

	return true, nil
end
