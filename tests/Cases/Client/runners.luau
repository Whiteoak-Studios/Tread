--[[
    Two sprinting players meet on the server and on the owner's delayed
    view. They stay apart through replay, hold the stop under input and
    leave it when the other runner turns or leaves view
--]]

--!strict
local Environment = require("../../Environment")
local Handle = require("../../Fixtures/Client/Handle")

local CASTS: string = "tests/Fixtures/Step/Collision.luau"
local TURN_DISTANCE: number = 26
local HIDE_DISTANCE: number = 29
local TELEPORT_DISTANCE: number = 25
local OWNER: number = 1
local OTHER: number = 2
local GENERATION: number = 1
local START: number = 100 -- Simulation and relay tick of the handshake
local DELAY: number = 0.15 -- Seconds, three relay ticks
local PENDING: number = 3 -- Commands the owner runs ahead of the server's replies
local TICKS: number = 42
local HOLD: number = 12 -- Ticks both keep sprinting into contact
local FLOOR: { [string]: any } = {
	name = "Floor",
	center = vector.create(0, -1, 0),
	size = vector.create(200, 2, 200),
	tilt = 0,
}

--[[
    The server alternates who moves first and sends the owner's result
    before the remote record for that tick. The second starting distance
    puts the resting contact either side of a relay rounding boundary
--]]

local function meet(distance: number, release: string, delay: number?, frames: number?): string?
	local crossing: boolean = release == "Cross"
	local render: number = frames or 1
	local rig: any = Handle.new({ start = false })
	local need: any = rig.globals.require
	local tread: any = rig.tread
	local Command: any = need(tread.Codec.Command)
	local Hulls: any = need(tread.Step.Hulls)
	local Math: any = need(tread.Step.Math)
	local Step: any = need(tread.Step)
	local World: any = need(tread.Step.World)
	local Casts: any = Environment.load(CASTS)
	local shared: any = rig.shared
	local width: number = shared.step.radius * 2
	local sample: any = rig.client.sample
	rig.client.sample = function (order: any)
		sample(order)
		order.forward = 1
		order.sprint = true
	end
	rig.client.interpolation.delay = delay or DELAY
	local dt: number = 1 / (render * shared.rates.simulation)

	local handle: any = rig.start()
	handle._world.collision = Casts({ FLOOR })
	local server: any =
		World.new(shared.step, shared.rates.simulation, Casts({ FLOOR }), shared.water, shared.rules, true)
	local corrections: number = 0
	handle:onCorrected(function (_: number, _: boolean)
		corrections += 1
	end)

	rig.handshake()
	rig.own(OWNER, GENERATION)
	rig.slots({ { slot = OTHER, generation = GENERATION, rig = "A" } })

	local feet: number = Math.quantize(rig.Constants.SKIN)
	local owner: any = rig.body(vector.create(0, feet, distance), 0, START)
	owner.grounded = true
	owner.mode = "Ground"
	local other: any = rig.copy(owner)
	other.position = vector.create(0, feet, 0)
	if crossing then
		-- A bot reaches the lane before the owner does, then runs through it.
		owner.position = vector.create(0, feet, distance / 2)
		other.position = vector.create(3 - distance / 2, feet, 0)
	end
	server.bodies = { owner, other }
	Hulls.createGrid(server)

	local run: any = Command.new()
	local charge: any = Command.new()
	rig.client.sample(run)
	rig.client.sample(charge)
	charge.yaw = if crossing then -math.pi / 2 else math.pi

	local function advance(body: any, order: any, tick: number): number?
		order.number = tick
		order.pressed.sprint = tick == 1
		local _: number, stuck: number? = Step.advance(body, order, server)
		Hulls.moved(server, body)

		return stuck
	end

	local function relay(tick: number)
		if release == "Loss" and tick >= 12 and tick <= 15 then
			return
		end
		local reveal: any = { slot = OTHER, generation = GENERATION, kind = if frames then "Npc" else "Player" }
		local record: any = { slot = OTHER, generation = GENERATION, position = other.position, word = rig.word(other) }
		rig.relay({ tick = START + tick, reveals = tick == 0 and { reveal } or {}, records = { record } })
	end

	rig.owner(owner)
	rig.frames(PENDING * render, dt)
	relay(0)

	-- A head-on pair must keep its order. A crossing pair must stay apart on at least one axis.
	local function separation(a: vector, b: vector): number
		local along: number = a.z - b.z
		return if crossing then math.max(math.abs(along), math.abs(a.x - b.x)) else along
	end

	local previous: vector? = nil
	local stopped: number? = nil
	local stop: number = 0
	local held: number = 0
	for tick: number = 1, TICKS do
		local left: boolean = stopped ~= nil and tick > stopped + HOLD
		if left and not crossing then
			charge.yaw = 0
		end

		server.tick = START + tick
		server.clock = server.tick
		Hulls.refresh(server)

		local first: boolean = tick % 2 == 0
		local stuck: number? = nil
		if first then
			stuck = advance(other, charge, tick)
		end
		local trapped: number? = advance(owner, run, tick)
		if not first then
			stuck = advance(other, charge, tick)
		end
		if stuck or trapped then
			return `A server body reported stuck at tick {tick}`
		end

		if separation(owner.position, other.position) < width then
			return `The server hulls overlapped at tick {tick}`
		end

		-- Read the rig pool on every render frame. Reading Predict.state after the reply alone
		-- misses a single misplaced frame between two simulation ticks.
		for frame: number = 1, render do
			rig.frames(1, dt)
			local posed: vector? = handle._rigs:placeOf(OWNER)
			local remote: vector? = handle._rigs:placeOf(OTHER)
			if posed and remote then
				local gap: number = separation(posed, remote)
				if gap < width then
					return `{release} left {gap} studs on tick {tick} frame {frame}`
				end
				if previous and (crossing or release == "Retreat") then
					if
						vector.magnitude(posed - previous)
						> 2 * shared.step.sprint * dt + rig.Constants.RECORD_QUANTUM
					then
						return `{release} jumped on tick {tick} frame {frame}`
					end
					if math.abs(posed.x) > rig.Constants.RECORD_QUANTUM then
						return `{release} moved the view sideways on tick {tick} frame {frame}`
					end
				end
				previous = posed
			end
		end

		rig.owner(owner)
		relay(tick)
		if crossing then
			continue
		end
		local predicted: any = rig.Predict.state()
		local drawn: any = handle._states[OTHER]
		local gap: number = predicted.position.z - drawn.position.z
		if (previous or release ~= "Close") and gap < width then
			return `Only {gap} studs separated the drawn centers at tick {tick}, below {width}`
		end

		if not stopped and owner.velocity.z == 0 and other.velocity.z == 0 then
			stopped = tick
			stop = owner.position.z
		end

		if stopped and not left then
			-- The first record after the omitted run arrives at tick 16 and must reach the pending commands.
			local settled: number = if release == "Loss" then 16 + PENDING else stopped + PENDING
			if owner.position.z ~= stop then
				return `The server let the runner creep from {stop} to {owner.position.z}`
			elseif tick == settled then
				held = corrections
			elseif tick > settled and (corrections ~= held or predicted.velocity.z ~= 0) then
				return `{release} held input restarted movement or replayed again at tick {tick}`
			end

			if tick == stopped + HOLD then
				if math.abs(predicted.position.z - stop) > rig.Constants.RECORD_QUANTUM then
					return `The owner settled at {predicted.position.z} while the server stopped at {stop}`
				end
				if release == "Hide" then
					rig.relay({
						tick = server.tick + 1,
						hides = { { slot = OTHER, generation = GENERATION, culled = true } },
					})
				elseif release == "Teleport" then
					other.epoch += 1
					other.position -= vector.create(0, 0, distance)
					relay(tick + 1)
				else
					continue
				end

				rig.frames(1)
				if rig.Predict.state().velocity.z >= 0 then
					return `The old pose still blocked a command after {release}`
				end

				return nil
			end
		end
	end

	if not previous then
		return "The remote runner never drew"
	end
	if crossing then
		if previous.z >= -width then
			return "The crossing bot still blocked a clear path"
		end
		return nil
	end
	if not stopped or rig.Predict.state().position.z >= stop - width then
		return "The runners failed to hold contact and then move away"
	end

	return nil
end

return function (): (boolean, string | nil)
	local failed: string? = meet(TURN_DISTANCE, "Turn")
		or meet(HIDE_DISTANCE, "Hide")
		or meet(TELEPORT_DISTANCE, "Teleport")
		or meet(TURN_DISTANCE, "Retreat", 0.20, 3)
		or meet(TURN_DISTANCE, "Cross", 0.20, 3)
		or meet(TURN_DISTANCE, "Loss", 0.10, 3)
		or meet(6, "Close", 0.10, 3)

	return failed == nil, failed
end
