--[[
    The clock cases' link: the real Predict and the real intake in one game,
    joined by a network whose one-way delays and Heartbeats a case sets, the
    server's tick run on its own accumulator, and every report counted
--]]

--!strict
local CopyWire = require("./CopyWire")
local Environment = require("../../Environment")
local Server = require("./Server")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local WALK_TICKS: number = 40 -- Ticks each way the input walks, forward then back, so the body stays on the floor
local FRAME: number = 1 / 60 -- Seconds between each side's frames, unless a case sets its own
local ONE_WAY: number = 0.05 -- Seconds each way a packet takes, unless a case sets its own
local TOLERANCE: number = Server.tolerance -- Seconds two events count as at once

type Packet = Server.Packet

-- What the rig counts, all of it since its window last opened
export type Window = {
	seconds: number,
	ticks: number, -- Server ticks run
	dropped: number, -- Ticks the server's Heartbeat dropped past its catch-up
	standIns: number, -- Ticks the body stepped a stand-in
	real: number, -- Ticks the body stepped a real command
	samples: number, -- Commands the client made
	moves: number, -- Moves the client sent
	numbers: { number }, -- The newest command number of each Move that carried any, in sending order
	corrections: number, -- Replays the client raised onCorrected for
	reports: { [string]: number }, -- Reports fired, by kind
	furthest: number, -- The furthest ahead an ahead report measured, 0 for none
	depths: { [number]: number }, -- OwnerStates sent, by their queue depth, acknowledgments among them
	leads: { number }, -- Each decoded Move's newest command less the newest tick stepped, in arrival order
	acks: number, -- Acknowledgments sent in place of an OwnerState
	trips: { number }, -- The round trip in commands each read the client's clock calibrates from would give
}

local Link = {}

--[[
    A window with nothing counted in it yet
--]]

local function newWindow(): Window
	return {
		seconds = 0,
		ticks = 0,
		dropped = 0,
		standIns = 0,
		real = 0,
		samples = 0,
		moves = 0,
		numbers = {},
		corrections = 0,
		reports = {},
		furthest = 0,
		depths = {},
		leads = {},
		acks = 0,
		trips = {},
	}
end

--[[
    A started link: the server's body on the fixture floor ticking from
    tick 1, the client waiting for its first OwnerState, each way 50 ms and
    each side's frames at 60 a second until the case changes them
--]]

function Link.new(): { [string]: any }
	local globals: any = Environment.load(GLOBALS)
	local tread: any = globals.game:GetService("ReplicatedStorage").Packages.Tread
	local fixtures: any = globals.game:GetService("ServerScriptService").Fixtures
	local load: (any) -> any = globals.require

	local Commands: any = load(tread.Server.Commands)
	local Connections: any = load(tread.Server.Connections)
	local Fields: any = load(tread.Codec.Fields)
	local Hash: any = load(tread.Codec.Hash)
	local OwnerState: any = load(tread.Codec.OwnerState)
	local Predict: any = load(tread.Client.Predict)
	local Reports: any = load(tread.Server.Reports)
	local Sequence: any = load(tread.Codec.Sequence)
	local Step: any = load(tread.Step)
	local World: any = load(tread.Step.World)
	local Scene: any = load(fixtures.Step.Scene)
	local Geometry: any = load(fixtures.Step.Geometry)
	local Example: any = load(fixtures.Config.Example)

	local shared: any = Example.shared()
	local client: any = Example.client()
	local server: any = Example.server()
	local layout: any = Fields.compile(shared.fields)
	local collision: any = load(fixtures.Step.Collision)(Geometry.parts)
	local rate: number = shared.rates.simulation

	--[[
	    The game's rules on both sides, which refuse nothing
	--]]

	local function rules(_: any, _: any): number
		return math.huge
	end

	local clientWorld: any = World.new(Scene.settings, rate, collision, nil, rules, false)
	local serverWorld: any = World.new(Scene.settings, rate, collision, nil, rules, true)

	local rig: { [string]: any } = {
		Predict = Predict,
		Sequence = Sequence,
		shared = shared,
		up = ONE_WAY, -- Seconds a Move takes to reach the server
		down = ONE_WAY, -- Seconds an OwnerState takes to reach the client
		serverFrame = FRAME, -- Seconds between the server's Heartbeats
		clientFrame = FRAME, -- Seconds between the client's frames
		catchUp = server.catchUp,
		acks = false, -- Whether a real command whose check agrees gets an acknowledgment in place of its OwnerState
		ackDelay = 0, -- Seconds an acknowledgment leaves after the OwnerState it stands in for would have
		fullEvery = nil :: number?, -- Ticks apart a full OwnerState goes though the check agreed, as with no checks
		now = 0,
		tick = 0, -- The newest tick the server ran, unwrapped
		newest = nil :: number?, -- The newest command number the client sent
		window = newWindow(),
	}

	-- The client walks forward and back, so a body the server steps on its commands moves and comes back
	local samples: number = 0
	local settings: any = {
		rates = shared.rates,
		ticks = shared.ticks,
		tolerances = shared.tolerances,
		smoothing = client.smoothing,
		layout = layout,

		sample = function (command: any)
			samples += 1
			rig.window.samples += 1
			command.forward = (samples // WALK_TICKS) % 2 == 0 and 1 or -1
			command.fields.slot = 0
			command.fields.shots = {}
		end,

		look = function (): (number, number, number, number)
			return 0, 0, 0, 0
		end,

		delay = function (): number
			return 0
		end,
	}

	local toServer: { Packet } = {}
	local toClient: { Packet } = {}
	local lastUp: number = 0
	local issued: boolean = false -- Whether a Move carried a command since the client's last read

	--[[
	    Puts each Move in flight, its wires copied, arriving no sooner than
	    the Move before it
	--]]

	local function send(move: any)
		local wires: { any } = {}
		for _, wire: any in move.commands do
			table.insert(wires, CopyWire(wire))
		end

		lastUp = math.max(rig.now + rig.up, lastUp)
		table.insert(toServer, {
			arrival = lastUp,
			command = move.command,
			acknowledged = move.acknowledged,
			received = move.received,
			delay = move.delay,
			wires = wires,
			tick = 0,
			depth = 0,
		})

		rig.window.moves += 1
		if #wires > 0 then
			rig.newest = move.command
			issued = true
			table.insert(rig.window.numbers, move.command)
		end
	end

	--[[
	    No relay sequence received and no mask, since the link sends no relay
	--]]

	local function acknowledged(): (number, number)
		return 0, 0
	end

	Predict.start(settings, clientWorld, send, acknowledged)
	Predict.onCorrected(function (_: number, _: boolean)
		rig.window.corrections += 1
	end)

	local serverFrame: () -> () = Server.start(
		rig,
		Commands,
		Connections,
		Hash,
		OwnerState,
		Reports,
		Step,
		Scene,
		Geometry,
		server,
		layout,
		serverWorld,
		toServer,
		toClient
	)

	local lastClient: number = 0
	local nextServer: number = rig.serverFrame
	local nextClient: number = rig.clientFrame

	--[[
	    A client frame: the OwnerStates and acknowledgments arrived by now
	    read, each one whose queue shows the trip with room left noting the
	    trip it gives when a command went since the last read, as the clock
	    calibrates, then the frame's time run
	--]]

	local function clientFrame()
		local ahead: number = shared.ticks.ahead

		while toClient[1] and toClient[1].arrival <= rig.now + TOLERANCE do
			local packet: Packet = table.remove(toClient, 1) :: Packet
			local newest: number? = rig.newest

			-- A command's number is the tick it runs on, so the trip is the newest sent less the tick and the queue
			if newest ~= nil and issued and packet.depth > 0 and packet.depth < ahead - 1 then
				table.insert(rig.window.trips, Sequence.difference(newest, packet.tick) - packet.depth)
			end

			issued = false
			Predict.receive(packet.data)
		end

		Predict.frame(rig.now - lastClient)
		lastClient = rig.now
	end

	--[[
	    Runs both sides for the seconds given, each event at its own time and
	    the server's first when both fall at once
	--]]

	function rig.run(seconds: number)
		local finish: number = rig.now + seconds
		local at: number = math.min(nextServer, nextClient)
		while at <= finish + TOLERANCE do
			rig.window.seconds += at - rig.now
			rig.now = at

			if nextServer <= at + TOLERANCE then
				serverFrame()
				nextServer = rig.now + rig.serverFrame
			end

			if nextClient <= at + TOLERANCE then
				clientFrame()
				nextClient = rig.now + rig.clientFrame
			end

			at = math.min(nextServer, nextClient)
		end

		rig.window.seconds += finish - rig.now
		rig.now = finish
	end

	--[[
	    Holds the server's next Heartbeat back by the seconds given, as a
	    stalled server frame does
	--]]

	function rig.stallServer(seconds: number)
		nextServer += seconds
	end

	--[[
	    Holds the client's next frame back by the seconds given
	--]]

	function rig.stallClient(seconds: number)
		nextClient += seconds
	end

	--[[
	    What was counted since the window last opened, and a new one opened
	--]]

	function rig.take(): Window
		local window: Window = rig.window
		rig.window = newWindow()

		return window
	end

	--[[
	    Runs the seconds given in a window of their own, and says whether the
	    server ran a real command every tick with no ahead, late or standIn
	    report, and every OwnerState's queue sat inside the lead band
	--]]

	function rig.settled(seconds: number): (boolean, string | nil)
		local ticks: any = shared.ticks
		rig.take()
		rig.run(seconds)

		local window: Window = rig.take()
		local ahead: number = window.reports.ahead or 0
		local late: number = window.reports.late or 0
		if window.standIns > 0 or ahead > 0 or late > 0 then
			local reports: string = `{ahead} ahead and {late} late reports`
			return false, `the server ran {window.standIns} stand-ins in {window.ticks} ticks, with {reports}`
		end

		for depth: number, count: number in window.depths do
			if depth < ticks.leadMin or depth > ticks.leadMax then
				return false,
					`{count} OwnerStates carried a queue of {depth}, outside {ticks.leadMin} to {ticks.leadMax}`
			end
		end

		return true, nil
	end

	return rig
end

return Link
