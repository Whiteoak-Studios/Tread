--[[
    Tread's own Volt endpoints on the server: the rates of those it hears,
    the sends it starts the characters, spectates and relay on, and what it
    does on a failure, a Move, a view, a join, a leave and a slot's change
--]]

--!strict
local Endpoints = {}

local AntiEsp = require(script.Parent.AntiEsp)
local Characters = require(script.Parent.Characters)
local Config = require(script.Parent.Parent.Config)
local Constants = require(script.Parent.Parent.Constants)
local Fields = require(script.Parent.Parent.Codec.Fields)
local Relay = require(script.Parent.Relay)
local Reliable = require(script.Parent.Parent.Codec.Reliable)
local Reports = require(script.Parent.Reports)
local ServerTypes = require(script.Parent.Config.Types.Server)
local Slots = require(script.Parent.Slots)
local Spawns = require(script.Parent.Characters.Spawns)
local Spectate = require(script.Parent.Spectate)
local State = require(script.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Taps = require(script.Parent.Taps)
local Tick = require(script.Parent.Tick)

local SLOTS: number = Constants.SLOTS
local SLOT_ENTRIES: number = Constants.MAX_SLOT_ENTRIES -- The most entries one Slots message carries
local TICK_WRAP: number = Store.TICK_WRAP

-- Volt's failures on Tread's scope by its kind, each reported under its own name, but for decode, a Move Volt refused,
-- which is schema
local FAILURES: { [string]: Reports.Kind } = {
	decode = "schema",
	rate = "rate",
	packet = "packet",
	handshake = "handshake",
	listener = "listener",
	handler = "handler",
	outgoing = "outgoing",
	queue = "queue",
	departed = "departed",
	budget = "budget",
}

type Key = ServerTypes.Key
type Layout = Fields.Layout
type Network = ServerTypes.Network
type PlatformEntry = State.PlatformEntry
type ServerSettings = Config.ServerSettings
type Shared = Config.Shared

local Joined: { Key } = Store.joined
local ReportCounts: { [string]: number } = Store.reportCounts

-- One slot table entry, carried alone in each change's message and rewritten for the next
local ChangeEntry: Reliable.Entry = { slot = 0, taken = nil :: { rig: Reliable.Rig, player: Instance? }? }
local Change: { Reliable.Entry } = { ChangeEntry }

-- The key of the rate each endpoint the server hears takes in the server settings: its name, its first letter lowered
local function rateKey(name: string): string
	return `{string.lower(string.sub(name, 1, 1))}{string.sub(name, 2)}`
end

--[[
    Sets the rate of every endpoint Tread's schema has the server hear from
    the server settings, and errors naming the first one they give none, at
    the caller of the server's start, which calls this directly
--]]

function Endpoints.bindRates(network: Network, server: ServerSettings)
	-- The settings' rates by endpoint name, which Config has checked hold one for each endpoint it knows
	local rates: any = server.rates

	for name: string, handle: any in network.events do
		if handle.on == nil then
			continue
		end

		local key: string = rateKey(name)
		local rate: any = rates[key]
		if rate == nil then
			error(`server.rates.{key} expected the {name} endpoint's rate, since Tread's server hears it`, 3)
		end

		network.rate(name, rate.perSecond, rate.burst)
	end
end

--[[
    Starts the characters, the spectates and the relay on Tread's sends,
    each counting the bytes it hands Volt, the relay on its workers when
    the settings give them, with anti-ESP's answers and marks
--]]

function Endpoints.startSends(network: Network, shared: Shared, server: ServerSettings, layout: Layout)
	Spawns.start({
		shared = shared,
		server = server,
		layout = layout,

		sendOwner = function (key: Key, data: buffer)
			network.Owner.fire(key, data)
			Store.bytesOut += buffer.len(data)
		end,

		sendDeath = function (keys: { Key }, character: number, body: number, x: number, y: number, z: number)
			network.Death.fireList(keys, character, body, x, y, z)
		end,

		sendTeleported = function (player: Player, facing: number)
			network.Teleported.fire(player, facing)
		end,
	})

	Spectate.start({
		limits = { lean = shared.step.lean, headCone = shared.step.headCone },

		-- One feed to every moderator watching a target, its bytes counted once a recipient
		sendFeed = function (keys: { Key }, data: buffer)
			network.Feed.fireList(keys, data)
			Store.bytesOut += buffer.len(data) * #keys
		end,

		sendSpectate = function (key: Key, target: number?, tick: number)
			network.Spectate.fire(key, target, tick)
		end,
	})

	-- With workers the relay hands each round anti-ESP's answers and its marks, and the stage gives up a round out past
	-- the timeout
	local relay: typeof(server.relay) = server.relay
	local answers: typeof(AntiEsp.answers)? = nil
	local asked: typeof(AntiEsp.asked)? = nil
	if relay and relay.workers and relay.workers > 0 and relay.timeout then
		answers = AntiEsp.answers
		asked = AntiEsp.asked
		Store.relayTimeout = relay.timeout
	end

	if relay and relay.clocks then
		Store.relayClocks = true
	end

	-- Each block goes to a viewer and its spectating moderators in one fireList, its bytes counted once a recipient.
	-- Anti-ESP keeps the pairs of each viewer relay.budget leaves, whether or not a budget is set now
	Relay.start({ shared = shared, server = server, layout = layout }, function (keys: { Key }, data: buffer)
		network.Relay.fireList(keys, data)
		Store.bytesOut += buffer.len(data) * #keys
		local read: typeof(Store.readBlock) = Store.readBlock
		if read then
			read(keys, data, false)
		end
	end, function (keys: { Key }, data: buffer)
		network.Withheld.fireList(keys, data)
		Store.bytesOut += buffer.len(data) * #keys
		local read: typeof(Store.readBlock) = Store.readBlock
		if read then
			read(keys, data, true)
		end
	end, function (key: Key): number
		local sent: number, pending: number = network.traffic(key)

		return sent + pending
	end, AntiEsp.isHidden, answers, asked, AntiEsp.passed)
end

--[[
    Sends a player or bot who just joined the slot table: every taken
    slot's entry, at most SLOT_ENTRIES a message
--]]

local function sendSlotTable(network: Network, key: Key)
	local entries: { Reliable.Entry } = {}

	for slot: number = 0, SLOTS - 1 do
		local generation: number, entry: Slots.Entry? = Slots.get(slot)
		if entry then
			local written: Reliable.Entry = { slot = 0, taken = nil }
			Reliable.write(written, slot, generation, entry.rig, entry.player)
			table.insert(entries, written)

			if #entries == SLOT_ENTRIES then
				network.Slots.fire(key, entries)
				entries = {}
			end
		end
	end

	if #entries > 0 then
		network.Slots.fire(key, entries)
	end
end

-- Sends a player or bot who just joined the two calls each platform keeps, the one before first, then the latest
local function sendCalls(network: Network, key: Key)
	for id: number, entry: PlatformEntry in Spawns.platforms() do
		local before: number? = entry.calledBefore
		if before ~= nil then
			network.Platform.fire(key, id, before % TICK_WRAP)
		end

		local latest: number? = entry.calledAt
		if latest ~= nil then
			network.Platform.fire(key, id, latest % TICK_WRAP)
		end
	end
end

-- Counts every report Tread raises by kind, and the stand-ins and late commands among them, for stats
local function count(_: Key?, kind: Reports.Kind, _: number | string)
	if kind == "standIn" then
		Store.standIns += 1
	elseif kind == "late" then
		Store.late += 1
	end

	local counted: number = ReportCounts[kind] or 0
	ReportCounts[kind] = counted + 1
end

--[[
    Connects what the server hears for as long as it runs: Volt's failures
    on Tread's scope, the Moves and views, each join, with the shared
    table's hash, and leave, each slot's change, and every report's count
--]]

function Endpoints.listen(network: Network, hash: number)
	-- Each lives as long as the server
	network.onFailure(function (player: Key?, kind: string, detail: string)
		local report: Reports.Kind? = FAILURES[kind]
		if report then
			Reports.fire(player, report, detail)
		else
			warn(`Volt failed on Tread's scope with {kind}, which Tread reports under no kind: {detail}`)
		end
	end)

	network.Move.on(Characters.file)
	network.View.on(Relay.setDistance)

	network.onJoin(function (key: Key)
		local ran: number = Tick.counts()
		table.insert(Joined, key)

		network.Shared.fire(key, hash, ran % TICK_WRAP)

		-- Before the slot table, so it lands before the client's first predicted step
		local gravity: number?, from: number? = Store.gravity, Store.gravityTick
		if gravity ~= nil and from ~= nil then
			network.Gravity.fire(key, gravity, from % TICK_WRAP)
		end

		sendSlotTable(network, key)
		sendCalls(network, key)
	end)

	network.onLeave(function (key: Key)
		local index: number? = table.find(Joined, key)
		if index then
			table.remove(Joined, index)
		end

		Characters.leave(key)
	end)

	Slots.onChange(function (slot: number, generation: number, previous: Slots.Entry?, current: Slots.Entry?)
		if current then
			Reliable.write(ChangeEntry, slot, generation, current.rig, current.player)
		else
			Reliable.write(ChangeEntry, slot, generation, nil, nil)
		end

		network.Slots.fireList(Joined, Change)

		if Taps.reliable then
			Taps.slot(slot, generation, previous, current)
		end
	end)

	Reports.connect(count)
end

return Endpoints
