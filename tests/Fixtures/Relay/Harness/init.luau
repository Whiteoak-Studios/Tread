--[[
    The relay cases' harness: the relay and its taps started on the example's
    tables and a stand-in clock, its viewers and its runs, with its bodies
    and its clients' reads merged on from the files beside it
--]]

--!strict
local Harness = {}
Harness.__index = Harness

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Tread = Packages.Tread
local Bodies = require(script.Bodies)
local Change = require(Tread.Codec.Change)
local Constants = require(Tread.Constants)
local Example = require(ServerScriptService.Fixtures.Config.Example)
local Fields = require(Tread.Codec.Fields)
local Reads = require(script.Reads)
local Relay = require(Tread.Server.Relay)
local Slots = require(Tread.Server.Slots)
local State = require(Tread.Step.State)
local Taps = require(Tread.Server.Taps)
local Types = require(script.Parent.Config.Types.Harness)

local MASK_BITS: number = 16 -- The sequences before the newest a client's acknowledgment covers
local WRAP: number = 2 ^ 16
local STEPS: number = 3 -- Mock steps that carry a flush across, as manualFlush.luau finds
local SLOTS: number = Constants.SLOTS
local LYING: number = 2 -- Anti-ESP's kind for a sleeper or body, whose answer a worker reads from its bit alone

type Client = Types.Client
type Fields = Types.Fields
type Network = Types.Network
type Passed = Types.Passed
type Self = Types.Harness
type Seen = Types.Seen
type State = State.State
type Viewer = Relay.Viewer

local function seen(): Seen
	return {
		sizes = {},
		lost = 0,
		sequences = {},
		reveals = {},
		pasts = {},
		hides = {},
		looks = {},
		footsteps = {},
		records = {},
		raws = {},
		changes = {},
		blocks = {},
		withheld = {},
	}
end

--[[
    A harness with the relay and its taps started on the example's shared
    and server tables, which tweak may change first, every viewer's traffic
    at the harness's own count and anti-ESP hiding whatever hide asks and
    giving whatever reason sets. With network, the first viewer is the
    mock's player and its blocks cross Volt.mock. With workers, the relay
    makes that many in the stand-in pool an override of RelayWorkers.Pool
    gives, which keeps the pool it made as made, and each run brings them in.
    The relay's clock is the harness's, which moves on by step at each read
    and reads no wall clock, and its passed port keeps each call, unless
    portless starts the relay with none
--]]

function Harness.new(
	network: boolean?,
	tweak: ((shared: any, server: any) -> ())?,
	workers: number?,
	portless: boolean?
): Self
	local shared = Example.shared()
	local server = Example.server()
	if tweak then
		tweak(shared, server)
	end

	if workers then
		server.relay = table.clone(server.relay or {})
		server.relay.workers = workers
	end

	local kinds: buffer = buffer.create(SLOTS)
	local teams: buffer = buffer.create(SLOTS * 8)
	buffer.fill(kinds, 0, LYING)
	for slot: number = 0, SLOTS - 1 do
		buffer.writef64(teams, slot * 8, 0 / 0)
	end

	local layout: Fields.Layout = Fields.compile(shared.fields)

	Slots.start(server.slots.reserve)

	local fields: Fields = {
		layout = layout,
		limits = { lean = shared.step.lean, headCone = shared.step.headCone },
		states = {} :: { [number]: State },
		commands = {} :: { [number]: State.Command },
		platforms = nil :: { [number]: vector }?,
		viewers = {} :: { Viewer },
		clients = {} :: { [any]: Client },
		hidden = {} :: { [any]: { [number]: boolean } },
		reasons = {} :: { [any]: { [number]: string } },
		traffic = 0,
		tick = 0,
		sends = {} :: { { any } },
		withheldSends = {} :: { { any } },
		network = nil :: Network?,
		pool = nil :: any,
		kinds = kinds,
		teams = teams,
		reads = 0,
		now = 0,
		step = 0,
		passed = {} :: { Passed },
	}
	local self: Self = setmetatable(fields, Harness) :: any

	local function clock(): number
		self.reads += 1
		self.now += self.step

		return self.now
	end

	local function passed(viewer: Viewer, slots: { number }, count: number)
		local copied: { number } = table.move(slots, 1, count, 1, {})
		table.insert(self.passed, { viewer = viewer, key = viewer.key, slots = copied, count = count })
	end

	local port: ((viewer: Viewer, slots: { number }, count: number) -> ())? = passed
	if portless then
		port = nil
	end

	Relay.start(
		{ shared = shared, server = server, layout = layout, clock = clock },
		function (keys: { any }, data: buffer)
			self:_deliver(keys, data)
		end,
		function (keys: { any }, data: buffer)
			self:_withhold(keys, data)
		end,
		function (_: any): number
			return self.traffic
		end,
		function (viewer: Viewer, slot: number): boolean
			local hidden: { [number]: boolean }? = self.hidden[viewer.key]

			return hidden ~= nil and hidden[slot] == true
		end,
		function (viewers: { Viewer }): any
			return self:_answers(viewers)
		end,
		function (_: Viewer, _: { number }, _: number)
			error("The harness's anti-ESP sets no quiet bit, so the relay hands it no mark")
		end,
		port
	)

	if workers then
		local Pool: any = require(Tread.Server.RelayWorkers.Pool)
		self.pool = Pool.made
		if self.pool == nil then
			error("The relay made no workers, or the pool's override kept none as made")
		end
	end

	Taps.start({
		layout = layout,
		wearing = Relay.wearing,

		reason = function (key: any, slot: number): any
			local reasons: { [number]: string }? = self.reasons[key]
			local reason: string? = reasons and reasons[slot]
			if reason == nil then
				return "Clear"
			end

			return reason
		end,
	})

	if network then
		-- The server first, so the player the client joins as is one it hears join
		local serverNetwork: any = require(Tread.Network.Server)
		local clientNetwork: any = require(Tread.Network.Client)
		local mock: any = require(Packages.Volt).mock

		clientNetwork.flush()
		for _ = 1, STEPS do
			mock:step()
		end

		local player: any = mock.players[1]
		self.network = { server = serverNetwork, client = clientNetwork, mock = mock, player = player }

		clientNetwork.Relay.on(function (data: buffer)
			self:_receive(player, data)
		end)

		clientNetwork.Withheld.on(function (data: buffer)
			self:_readWithheld(player, data)
		end)
	end

	return self
end

--[[
    A new viewer with no character at the origin: the mock's player for the
    first one on a network harness, else a key of its own
--]]

function Harness.viewer(self: Self, name: string): Client
	local network: Network? = self.network
	local key: any = { Name = name }
	if network and #self.viewers == 0 then
		key = network.player
	end

	local viewer: Viewer =
		{ key = key, slot = nil, position = vector.zero, acknowledged = 0, received = 0, target = nil }
	local client: Client = {
		viewer = viewer,
		lose = 0,
		lag = 0,
		sent = {},
		newest = 0,
		received = {},
		drawn = {},
		store = Change.store(),
		seen = seen(),
	}

	table.insert(self.viewers, viewer)
	self.clients[key] = client
	self.hidden[key] = {}
	self.reasons[key] = {}

	return client
end

-- Sets the viewer a client's viewer spectates, or ends its spectate with nil
function Harness.watch(self: Self, client: Client, target: Client?)
	if target then
		client.viewer.target = target.viewer.key
	else
		client.viewer.target = nil
	end
end

--[[
    One relay tick: every client's view of the run starts empty, the relay
    runs, its workers' round is delivered and brought in, a network harness
    flushes and steps the mock, the taps hand their frames to their sinks as
    the relay stage does, and each viewer's acknowledgment is what its
    client had read lag runs before
--]]

function Harness.run(self: Self)
	self.tick += 1
	self.sends = {}
	self.withheldSends = {}
	self.passed = {}

	for _, client: Client in self.clients do
		client.seen = seen()
	end

	Relay.run(self.tick, self.viewers, self.states, self.commands, self.platforms)

	local pool: any = self.pool
	if pool then
		pool:deliver()
		if not Relay.finish() then
			error("The relay's round was still out after its pool delivered every round sent")
		end
	end

	local network: Network? = self.network
	if network then
		network.server.flush()

		for _ = 1, STEPS do
			network.mock:step()
		end
	end

	if Taps.observing then
		Taps.finish(self.tick)
	end

	for _, client: Client in self.clients do
		local mask: number = 0

		for back: number = 1, MASK_BITS do
			if client.received[(client.newest - back) % WRAP] then
				mask += 2 ^ (back - 1)
			end
		end

		-- The acknowledgment reaches the relay lag runs after the client read what it covers
		table.insert(client.sent, { newest = client.newest, mask = mask })
		if #client.sent > client.lag then
			local arrived: { newest: number, mask: number } = table.remove(client.sent, 1) :: any
			client.viewer.acknowledged = arrived.newest
			client.viewer.received = arrived.mask
		end
	end
end

-- Runs count relay ticks
function Harness.runs(self: Self, count: number)
	for _ = 1, count do
		self:run()
	end
end

Harness.Relay = Relay
Harness.Slots = Slots
Harness.Taps = Taps
Harness.Turn = require(Tread.Server.Relay.Turn) -- The relay's own in-process core, whose world a case may read

local _: Types.Own, _: Types.Bodies, _: Types.Reads = Harness, Bodies, Reads
local _: typeof(Bodies), _: typeof(Reads) = {} :: Types.Bodies, {} :: Types.Reads

-- The bodies and the clients' reads are defined in the files beside this one, and a name defined twice is a bug
local parts: { any } = { Bodies, Reads }

for _, part in parts do
	for name: string, method in part do
		assert(Harness[name] == nil, `Harness.{name} is defined twice`)
		Harness[name] = method
	end
end

return Harness
