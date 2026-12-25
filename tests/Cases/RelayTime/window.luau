--[[
    A wire wrap inside a constant-speed track. Place records on the
    simulation timeline and read the full history between its actual
    samples. Even a sparse viewer must recover the same path and speed.
--]]

--!strict
local Handle = require("../../Fixtures/Client/Handle")
local RelayTime = require("../../Trials/RelayTime")

local WIRE: number = 2 ^ 16
local FIRST: number = WIRE - 5
local SAMPLES: number = 8
local SLOT: number = 3
local RISE: number = 0.5 -- Studs per simulation step
local SUBDIVISIONS: number = 8
local CLOSE: number = 1e-5

local function compare(rates: RelayTime.Rates): (boolean, string | nil)
	local rig: any = Handle.new({ start = false })
	rig.shared.rates = rates
	rig.start()
	local globals: any = rig.globals
	local History: any = globals.require(rig.tread.Server.History)
	local Record: any = globals.require(rig.tread.Codec.Record)
	local Example: any = globals.require(globals.game:GetService("ServerScriptService").Fixtures.Config.Example)
	local settings: any = Example.server()
	History.start(rig.shared, settings)

	local limits: any = { lean = rig.shared.step.lean, headCone = rig.shared.step.headCone }
	local state: any = rig.State.new()
	local drawn: any = rig.State.new()
	local size: number = rig.Constants.RECORD_BYTES
	local timestamps: buffer = buffer.create(SAMPLES * 8)
	local records: buffer = buffer.create(SAMPLES * size)
	local firstStep: number = RelayTime.step(rates, FIRST)
	local finalStep: number = RelayTime.step(rates, FIRST + SAMPLES - 1)
	local count: number = 0

	for index: number = FIRST, FIRST + SAMPLES - 1 do
		local step: number = RelayTime.step(rates, index)
		state.position = vector.create((step - firstStep) * RISE, 0, 0)
		History.write(SLOT, index, state, 0)
		if index == WIRE - 1 or index == WIRE + 1 then
			continue
		end

		local record: any = Record.new()
		record.position = state.position
		record.slot = SLOT
		Record.write(record, records, count * size, limits)
		buffer.writef64(timestamps, count * 8, RelayTime.at(rates, index))
		count += 1
	end

	local speed: number = rates.simulation * RISE
	for part: number = 0, (finalStep - firstStep) * SUBDIVISIONS do
		local step: number = firstStep + part / SUBDIVISIONS
		local time: number = step * rates.relay / rates.simulation
		local expected: number = (step - firstStep) * RISE
		local sample: any = History.sampleAt(SLOT, RelayTime.index(rates, time))
		if not sample or math.abs(sample.position.x - expected) > CLOSE then
			return false, `History missed {expected} at step {step}`
		end

		local visible: boolean = rig.Interpolate.sample(timestamps, records, 0, count - 1, count, time, drawn)
		if
			not visible
			or math.abs(drawn.position.x - expected) > CLOSE
			or math.abs(drawn.velocity.x - speed) > CLOSE
		then
			return false, `Viewer missed position {expected} or speed {speed} at step {step}`
		end
	end

	-- An epoch change off the uniform grid stays on the older side right up to its actual sample
	local nextIndex: number = FIRST + SAMPLES
	local nextTime: number = RelayTime.at(rates, nextIndex)
	local previous: vector = state.position
	state.position = vector.create(50, 0, 0)
	state.epoch += 1
	History.write(SLOT, nextIndex, state, 0)
	local before: any = History.sampleAt(SLOT, RelayTime.index(rates, nextTime - CLOSE))
	if not before or before.position ~= previous then
		return false, "A history read crossed an epoch before its sample"
	end
	local after: any = History.sampleAt(SLOT, RelayTime.index(rates, nextTime))
	if not after or after.position ~= state.position then
		return false, "A history read missed the epoch change on its sample"
	end

	return true, nil
end

return function (): (boolean, string | nil)
	for _, rates: RelayTime.Rates in RelayTime.rates do
		local pass: boolean, reason: string? = compare(rates)
		if not pass then
			return false, `{rates.simulation}/{rates.relay} {reason}`
		end
	end

	return true, nil
end
