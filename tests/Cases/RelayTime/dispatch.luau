--[[
    A moving platform's rider in history and on the observer's tap. A
    catch-up records both steps that owe samples but sends only the final
    view, whose owner carries the simulation tick that wrote the sample.
--]]

--!strict
local roblox: any = require("@lune/roblox")

local RelayTime = require("../../Trials/RelayTime")
local Rig = require("../../Fixtures/Server/Rig")

local SIMULATION: number = 30
local RELAY: number = 20
local PLATFORM: number = 1
local RISE: number = 0.125 -- Studs each simulation tick
local BASE: number = 3
local START: number = 30 -- One second for the rider to settle
local STEPS: number = 4 -- Ends just before two consecutive relay opportunities
local CATCH_UP: number = 2
local CLOSE: number = 1 / 32 -- The history's vertical quantum

return function (): (boolean, string | nil)
	local rig: Rig.Rig = Rig.new(function (shared: any)
		shared.rates = { simulation = SIMULATION, relay = RELAY }
	end)
	local server: any = rig:start()
	local tread: any = rig.tread
	local Characters: any = rig:require(tread.Server.Characters)
	local Tap: any = rig:require(tread.Codec.Tap)
	local Fields: any = rig:require(tread.Codec.Fields)
	local OwnerState: any = rig:require(tread.Codec.OwnerState)
	local State: any = rig:require(tread.Step.State)
	local layout: any = Fields.compile(rig.shared.fields)
	local limits: any = { lean = rig.shared.step.lean, headCone = rig.shared.step.headCone }
	local rates: RelayTime.Rates = rig.shared.rates

	local x: number, z: number = -15, 10
	server:addPlatform({
		id = PLATFORM,
		boxes = { { center = roblox.Vector3.zero, size = roblox.Vector3.new(8, 1, 8) } },
		path = function (tick: number, calledAt: number?): any
			local rise: number = calledAt and (tick - calledAt) * RISE or 0

			return roblox.Vector3.new(x, rig.floor + BASE + rise, z)
		end,
	})

	local client: any = rig:require(tread.Network.Client)
	client.flush()
	rig:deliver()

	local player: any = rig.mock.players[1]
	local rider: any = server:create(player, roblox.CFrame.new(x, rig.floor + BASE + 1, z))
	local frames: { [number]: buffer } = {}
	local stop: () -> () = server:observe(player, function (tick: number, data: buffer)
		frames[tick] = data
	end)

	local samples: { [number]: number } = {}
	local history: any = Characters.history
	Characters.history = function (tick: number, index: number)
		history(tick, index)
		samples[index] = tick
	end

	rig:tick(START)
	server:callPlatform(PLATFORM)
	rig:tick(STEPS)
	rig.frames:run(CATCH_UP / rig.rate)
	stop()

	local last: number = (START + STEPS + CATCH_UP) * RELAY / SIMULATION
	local stats: any = server:stats()
	if stats.relaySkipped ~= 1 or frames[last - 1] or not frames[last] or #rig:reported("stage") ~= 0 then
		return false, "The catch-up failed to omit exactly the earlier view"
	end

	local owner: any = State.new()
	local previous: number = 0
	for index: number = 1, last do
		local step: number = RelayTime.step(rates, index)
		if samples[index] ~= step then
			return false, `Sample {index} came from step {samples[index]}, expected {step}`
		end

		if index ~= last - 1 then
			local frame: any = Tap.read(frames[index], limits)
			if frame.tick ~= index or not frame.owner or #frame.owner.looks ~= step - previous then
				return false, `Frame {index} lost its relay tick, owner, or command looks`
			end

			local data: buffer = frame.owner.data
			OwnerState.read(data, 0, buffer.len(data), owner, layout, limits)
			if owner.tick ~= step then
				return false, `Tap {index} names simulation step {owner.tick}, expected {step}`
			end

			previous = step
		end

		if index > RELAY then
			local expected: number = rig.floor + BASE + 0.5 + (step - START - 1) * RISE
			local riderAt: any = server:sampleAt(rider, index, step)
			if
				not riderAt
				or rider:getState().platform ~= PLATFORM
				or math.abs(riderAt.position.Y - expected) > CLOSE
			then
				return false, `At sample {index} the rider missed the step {step} lift height {expected}`
			end

			-- Moving a shot ahead moves the platform with its command time, leaving the local sample alone
			local nextStep: any = server:sampleAt(rider, index, step + 1)
			if math.abs(nextStep.position.Y - expected - RISE) > CLOSE then
				return false, `At sample {index} the platform ignored the shot's command time`
			end
		end
	end

	return true, nil
end
