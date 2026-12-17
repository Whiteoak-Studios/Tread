--[[
    The server's half of the clock cases' link: the real intake on the bot's
    connection, the body it steps on the server's own accumulator, and each
    report and tick counted into the link's window
--]]

--!strict
local BOT: string = "Bot" -- The connection's key's Name
local BOT_RTT: number = 0.1 -- Seconds the bot connection reports, which nothing here reads
local WRAP: number = 2 ^ 16 -- A command number and a wire tick are u16
local SPAWN_X: number = -20 -- On the fixture floor, with 50 studs clear along -Z
local SPAWN_Z: number = 25
local BUFFER_BYTES: number = 128 -- Past the largest OwnerState
local ACK_BYTES: number = 5 -- An acknowledgment's: an OwnerState's command, tick and queue depth
local TOLERANCE: number = 1e-9 -- Seconds two events count as at once

-- A packet in flight, which arrives at its time and no sooner than the one sent before it
export type Packet = {
	arrival: number,
	command: number,
	acknowledged: number,
	received: number,
	delay: number,
	wires: { any },
	data: buffer?,
	tick: number, -- An OwnerState's or acknowledgment's wire tick and queue depth
	depth: number,
}

local Server = {}

Server.tolerance = TOLERANCE -- The link's clock and its client's frames count events this close as at once

--[[
    Starts the server's half on a link's rig, whose relay rate must be its
    simulation rate: the report listener, the intake with the bot's
    connection, and the body on the fixture floor. Hands back the server's
    Heartbeat, which the link's clock runs
--]]

function Server.start(
	rig: { [string]: any },
	Commands: any,
	Connections: any,
	Hash: any,
	OwnerState: any,
	Reports: any,
	Step: any,
	Scene: any,
	Geometry: any,
	server: any,
	layout: any,
	serverWorld: any,
	toServer: { Packet },
	toClient: { Packet }
): () -> ()
	local Sequence: any = rig.Sequence
	local shared: any = rig.shared
	local rate: number = shared.rates.simulation
	local limits: any = { lean = shared.step.lean, headCone = shared.step.headCone }

	if shared.rates.relay ~= rate then
		error("The link sends an OwnerState every tick, so it takes a relay rate equal to the simulation rate")
	end

	Reports.connect(function (_: any, kind: string, measurement: number | string)
		local reports: { [string]: number } = rig.window.reports
		reports[kind] = (reports[kind] or 0) + 1

		if kind == "ahead" and type(measurement) == "number" then
			rig.window.furthest = math.max(rig.window.furthest, measurement)
		end
	end)

	Commands.start(shared, layout)
	Connections.start(server.rewind.rttSmoothing, { rtt = BOT_RTT })

	local connection: any = Connections.add({ Name = BOT })
	local body: any = Scene.state(vector.create(SPAWN_X, Geometry.floor, SPAWN_Z), true)
	body.fields = { beingRevived = false }
	body.block = { sinceJump = 0, sinceShot = 15 }
	rig.body = body

	local inbound: { Packet } = {}
	local lastDown: number = 0
	local checks: { [number]: number } = {} -- The newest check the server heard for each command number
	local scratch: buffer = buffer.create(BUFFER_BYTES)
	local pending: number = 0 -- Ticks the server's accumulator owes
	local lastServer: number = 0

	--[[
	    One server tick: the Moves that arrived decoded, each command's newest
	    check kept, the body stepped, and its OwnerState put in flight, or in
	    acknowledgment mode its first bytes alone a while later when the
	    command it ran was real and its check agreed
	--]]

	local function serverTick()
		for _, packet: Packet in inbound do
			-- A Move with no command carries no number to measure
			if #packet.wires > 0 then
				table.insert(rig.window.leads, Sequence.difference(packet.command, rig.tick % WRAP))
			end

			for index: number, wire: any in packet.wires do
				checks[(packet.command - (index - 1)) % WRAP] = wire.check
			end

			Commands.receive(
				connection,
				packet.command,
				packet.acknowledged,
				packet.received,
				packet.delay,
				packet.wires
			)
		end

		table.clear(inbound)

		rig.tick += 1
		rig.window.ticks += 1

		local wire: number = rig.tick % WRAP
		local command: any, standIn: boolean = Commands.take(connection, wire)
		if standIn then
			rig.window.standIns += 1
		else
			rig.window.real += 1
		end

		serverWorld.tick = wire
		Step.advance(body, command, serverWorld)

		body.depth = Commands.depth(connection)
		rig.window.depths[body.depth] = (rig.window.depths[body.depth] or 0) + 1

		local length: number = OwnerState.write(body, scratch, 0, layout, limits)
		local late: number = 0

		local every: number? = rig.fullEvery
		local forced: boolean = every ~= nil and rig.tick % every == 0
		if rig.acks and not standIn and not forced then
			local hash: number = Hash.range(scratch, ACK_BYTES, length - ACK_BYTES)

			if checks[command.number] == hash then
				length = ACK_BYTES
				late = rig.ackDelay
				rig.window.acks += 1
			end
		end

		local data: buffer = buffer.create(length)
		buffer.copy(data, 0, scratch, 0, length)

		lastDown = math.max(rig.now + rig.down + late, lastDown)
		table.insert(toClient, {
			arrival = lastDown,
			command = 0,
			acknowledged = 0,
			received = 0,
			delay = 0,
			wires = {},
			data = data,
			tick = wire,
			depth = body.depth,
		})
	end

	--[[
	    A Heartbeat: the Moves arrived by now handed over, then the ticks
	    owed, at most the catch-up and the rest dropped
	--]]

	local function serverFrame()
		while toServer[1] and toServer[1].arrival <= rig.now + TOLERANCE do
			table.insert(inbound, table.remove(toServer, 1) :: Packet)
		end

		pending += (rig.now - lastServer) * rate
		lastServer = rig.now

		local due: number = math.floor(pending + TOLERANCE)
		if due <= 0 then
			return
		end

		pending = math.max(pending - due, 0)

		local running: number = math.min(due, rig.catchUp)
		rig.window.dropped += due - running

		for _ = 1, running do
			serverTick()
		end
	end

	return serverFrame
end

return Server
