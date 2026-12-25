--[[
    A fresh owner on the fixture floor at the rates under test. The real
    prediction, command checks and Move codec run through a local send
    that records each Move and checks its sample order
--]]

--!strict
local Environment = require("../Environment")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local SLOTS: number = 7 -- The fixture's command field ranges from 0 to 6
local SEQUENCE: number = 7
local MASK: number = 3
local DELAY: number = 0.15 -- Seconds
local DELAY_MS: number = 150
local GROUND: boolean = true
local ON_SERVER: boolean = false
local ACK_DEPTH: number = 1 -- Within the lead band

local Cadence = {}

--[[
    The same ack and delay go on every Move. The selected slot changes on
    every issued command, so a repeat in the wrong place is visible even
    across the command number wrap
--]]

function Cadence.new(simulation: number, relay: number): any
	local globals: any = Environment.load(GLOBALS)
	local read: any = globals.require
	local tread: any = globals.game:GetService("ReplicatedStorage").Packages.Tread
	local fixtures: any = globals.game:GetService("ServerScriptService").Fixtures
	local Example: any = read(fixtures.Config.Example)
	local Scene: any = read(fixtures.Step.Scene)
	local Geometry: any = read(fixtures.Step.Geometry)
	local Move: any = read(tread.Codec.Move)
	local OwnerState: any = read(tread.Codec.OwnerState)
	local Predict: any = read(tread.Client.Predict)
	local constants: any = read(tread.Constants)
	local shared: any = Example.shared()
	local client: any = Example.client()
	shared.rates = { simulation = simulation, relay = relay }
	read(tread.Config).client(shared, client)

	local collision: any = read(fixtures.Step.Collision)({ Geometry.parts[1] })
	local world: any = read(tread.Step.World).new(shared.step, simulation, collision, nil, shared.rules, ON_SERVER)
	local layout: any = read(tread.Codec.Fields).compile(shared.fields)
	local limits = { lean = shared.step.lean, headCone = shared.step.headCone }
	local rig: any = { samples = 0, moves = {}, Predict = Predict }
	local incoming: any = Move.incoming()

	local function sample(command: any)
		rig.samples += 1
		command.fields.slot = rig.samples % SLOTS
		command.fields.shots = {}
	end

	local function send(move: any)
		assert(
			move.acknowledged == SEQUENCE and move.received == MASK and move.delay == DELAY_MS,
			"Lost the acks or delay"
		)
		local failed = Move.decode(
			move.command,
			move.acknowledged,
			move.received,
			move.delay,
			move.commands,
			layout,
			limits,
			incoming
		)
		assert(not failed, `Move failed at field {failed}`)
		for index: number = 1, incoming.count do
			local slot: number = incoming.commands[index].fields.slot
			assert(slot == (rig.samples - index + 1) % SLOTS, `Wrong command at position {index}`)
			assert(move.commands[index].check ~= 0, "The prediction had no check")
		end
		table.insert(rig.moves, { newest = move.command, count = incoming.count, samples = rig.samples })
	end

	Predict.start(
		{
			rates = shared.rates,
			ticks = shared.ticks,
			tolerances = shared.tolerances,
			smoothing = client.smoothing,
			layout = layout,
			sample = sample,
			look = function (): (number, number, number, number)
				return 0, 0, 0, 0
			end,
			delay = function (): number
				return DELAY
			end,
		},
		world,
		send,
		function (): (number, number)
			return SEQUENCE, MASK
		end
	)

	function rig.spawn(number: number)
		local state: any = Scene.state(vector.create(0, Geometry.floor, 0), GROUND)
		state.command, state.tick, state.depth = number, number, ACK_DEPTH
		state.fields, state.block = { beingRevived = false }, { sinceJump = 0, sinceShot = 15 }
		local scratch: buffer = buffer.create(constants.MAX_OWNER_STATE)
		local length: number = OwnerState.write(state, scratch, 0, layout, limits)
		local data: buffer = buffer.create(length)
		buffer.copy(data, 0, scratch, 0, length)
		Predict.receive(data)
	end

	function rig.ack(number: number, depth: number)
		local ack: buffer = buffer.create(constants.OWNER_ACK_BYTES)
		buffer.writeu16(ack, 0, number)
		buffer.writeu16(ack, 2, number)
		buffer.writeu8(ack, 4, depth)
		Predict.receive(ack)
	end

	function rig.frames(count: number, dt: number?)
		for _ = 1, count do
			Predict.frame(dt or world.delta)
		end
	end

	return rig
end

return Cadence
