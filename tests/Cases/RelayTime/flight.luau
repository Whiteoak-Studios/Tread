--[[
    A shot on a tick with no relay opportunity continues on a continuous
    clock. Every step advances the command tick used for riders with the shot
    while preserving its original rewind.
--]]

--!strict
local DevServer = require("../../Fixtures/DevServer/Harness")
local Rig = require("../../Fixtures/Server/Rig")

local SIMULATION: number = 30
local RELAY: number = 20
local BOW: number = 2
local SETTLE: number = 30 -- The next tick starts no relay
local DELAY: number = 100 -- Milliseconds, the floor
local CLAIM: number = 17 -- Within one relay tick of the expected 16 and two thirds
local CLOSE: number = 1e-8

return function (): (boolean, string | nil)
	local dev: DevServer.Loaded = DevServer.load()
	local Shots: any = dev.require(dev.game:GetService("ServerScriptService").Server.Fixtures.Shots)
	local weapon: any = dev.require(dev.game:GetService("ReplicatedStorage").Shared.Dev.BallisticsConfig).weapons[BOW]
	local steps: number = math.ceil(weapon.range * SIMULATION / weapon.speed)
	local rig: Rig.Rig = Rig.new(function (shared: any, settings: any)
		shared.rates = { simulation = SIMULATION, relay = RELAY }
		settings.beforeCommand = Shots.queue
	end)
	local server: any = rig:start()
	local tread: any = rig.tread
	rig:require(tread.Server.Commands).setClock(function (): number
		return 0
	end)
	local client: any = rig:require(tread.Network.Client)
	client.flush()
	rig:deliver()

	local firing: number = SETTLE + 1
	local shooter: any = server:create(rig.mock.players[1], rig:at(-36, 7))
	local target: any = server:createNpc(rig:at(36, 14))
	local samples: { number } = {}
	local ticks: { number } = {}
	local read: any = server.sampleAt
	server.sampleAt = function (self: any, body: any, time: number, tick: number): any
		if body == target then
			table.insert(samples, time)
			table.insert(ticks, tick)
		end

		return read(self, body, time, tick)
	end

	Shots.start(server, rig.shared, rig.settings)
	rig:tick(SETTLE)
	rig:deliver()

	local Command: any = rig:require(tread.Codec.Command)
	local Fields: any = rig:require(tread.Codec.Fields)
	local Move: any = rig:require(tread.Codec.Move)
	local order: any = Command.new()
	order.number = firing
	order.fields =
		{ slot = BOW, shots = { { sequence = 1, class = 0, renderTick = CLAIM, fraction = 0, yaw = 0, pitch = 0 } } }
	local move: any = Move.new()
	local limits: any = { lean = rig.shared.step.lean, headCone = rig.shared.step.headCone }
	Move.encode(move, { order }, 1, 0, 0, DELAY, Fields.compile(rig.shared.fields), limits)
	client.Move.fire(move.command, move.acknowledged, move.received, move.delay, move.commands)
	client.flush()
	rig:deliver()
	rig:tick(steps)

	local results: { any } = Shots.results()
	local result: any = results[1]
	if #results ~= 1 or result.reason ~= "range" or result.shooter ~= shooter or #samples ~= steps then
		return false, `The shot made {#samples} reads in {steps} flight steps, with {#results} results`
	elseif result.fired ~= firing or result.renderTime ~= CLAIM or not result.inside or #rig:reported("band") ~= 0 then
		return false, `The shot fired on {result.fired} at time {result.renderTime}, inside {result.inside}`
	end

	for index: number, time: number in samples do
		local tick: number = firing + index - 1
		local expected: number = CLAIM + (index - 1) * RELAY / SIMULATION
		if tick ~= ticks[index] or math.abs(time - expected) > CLOSE then
			return false, `Read {index} used step {ticks[index]} and time {time}, expected {tick} and {expected}`
		end
	end

	return true, nil
end
