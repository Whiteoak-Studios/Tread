--[[
    The sides the relay's anti-ESP worker cases run alike: each a relay with
    the real anti-ESP in an environment of its own, logging what it sends,
    asks and marks, and the generator, names and wall the sides share
--]]

--!strict
local Environment = require("../../Environment")
local StandIn = require("./StandIn")
local Twins = require("../AntiEsp/Twins")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local CONSTANTS: string = "src/Constants.luau"
local POOL: string = "ReplicatedStorage.Packages.Tread.Server.RelayWorkers.Pool"
local SLOTS: number = Environment.load(CONSTANTS).SLOTS -- The slot table's size, so one past its last slot
local ROW_BYTES: number = SLOTS // 8
local MODULUS: number = 2 ^ 31 - 1 -- Park and Miller's generator
local MULTIPLIER: number = 16807
local RTT: number = 0.2 -- Every bot viewer's round trip, inside the example's look-ahead clamp
local BUDGET: number = 60 -- Seconds a slice may take, so no side's tests run out on a loaded machine

-- Park and Miller's generator, each call its next draw, from 0 up to below 1
export type Generator = () -> number

-- A client that reads every block it is sent
export type Client = {
	newest: number,
	received: { [number]: boolean },
}

-- One relay with anti-ESP in an environment of its own, and what it sent, asked, marked, cast and tapped this step
export type Side = {
	name: string,
	Relay: any,
	AntiEsp: any,
	Slots: any,
	Taps: any,
	Connections: any,
	State: any,
	states: { [number]: any },
	viewers: { any },
	byName: { [string]: any },
	pool: any,
	log: { string },
	frames: { string },
	rays: { vector }, -- Each ray's origin and direction this step, in turn
	clients: { [any]: Client },
	failure: string, -- What the step's run or finish threw, empty for nothing
	lyingTests: number, -- What AntiEsp.lying gave after the step, read once since it counts from its last call
	lyingWaiting: number,
	quiet: buffer?, -- A checked side's last export's quiet rows, while its round's asks are replayed
	rows: { [any]: number }, -- And each viewer's row in them
}

-- A case's checks on a side: the worker whose own hand-in a corrupt step cuts short, whether every quiet row is
-- emptied, a check of each ask once it is logged, and one of each mark call before its marks are
export type Checks = {
	failing: number,
	emptied: boolean?,
	ask: (built: Side, viewer: any, slot: number) -> (),
	mark: () -> (),
}

-- The sides a case runs and what they share: the generator, each key's name, the wall and the slices' clock
export type Scene = {
	random: Generator,
	names: { [any]: string },
	walls: Twins.Walls,
	sides: { Side },
	everyone: { any }, -- Every viewer's key, in the order each joined
	corrupt: boolean, -- Whether a step's worker runs hand a checked side's failing worker an own too short to read
	now: number, -- Seconds on the slices' clock
	add: (name: string, workers: number?, checks: Checks?) -> Side,
}

local AntiEspSides = {}

AntiEspSides.slots = SLOTS
AntiEspSides.budget = BUDGET

--[[
    Park and Miller's generator started from a seed
--]]

local function generator(seed: number): Generator
	local value: number = seed

	return function (): number
		value = value * MULTIPLIER % MODULUS

		return value / MODULUS
	end
end

--[[
    A scene built afresh from a case's seed: its generator, the names its
    keys go by, an open wall, and no side or viewer until the case adds them
--]]

function AntiEspSides.new(seed: number): Scene
	local names: { [any]: string } = {}
	local walls: Twins.Walls = Twins.walls()
	local sides: { Side } = {}
	local scene: Scene

	--[[
	    The keys' names in order, a question mark for a key with none
	--]]

	local function label(keys: { any }): string
		local labels: { string } = {}
		for index: number, key: any in keys do
			labels[index] = names[key] or "?"
		end

		return table.concat(labels, ",")
	end

	--[[
	    A relay and anti-ESP started on the example's tables: serially, or
	    on workers in a stand-in pool when given. A checked side's pool hands
	    its failing worker an own too short to read while the scene
	    corrupts, its answers keep their quiet rows for its asks' check or
	    empty them, and its asks and marks are checked
	--]]

	local function add(name: string, workers: number?, checks: Checks?): Side
		local emptied: boolean? = checks and checks.emptied
		local made: { [string]: any } = {}

		--[[
		    The stand-in pool the relay makes in place of its Actor pool, its
		    send wrapped on a checked side
		--]]

		function made.new(count: number, poolName: string, remote: any, settings: any): any
			local inner: any = StandIn.new(count, poolName, remote, settings)
			if checks then
				local send: any = inner.send
				local failing: number = checks.failing

				inner.send = function (self: any, worker: number, round: number, shared: buffer, own: buffer)
					if scene.corrupt and worker == failing then
						own = buffer.create(0)
					end

					send(self, worker, round, shared, own)
				end
			end

			made.made = inner

			return inner
		end

		local globals: any = Environment.load(GLOBALS, { [POOL] = made })
		local game: any = globals.game
		local tread: any = game:GetService("ReplicatedStorage").Packages.Tread
		local require: any = globals.require
		local Example: any = require(game:GetService("ServerScriptService").Fixtures.Config.Example)

		local built: Side = {
			name = name,
			Relay = require(tread.Server.Relay),
			AntiEsp = require(tread.Server.AntiEsp),
			Slots = require(tread.Server.Slots),
			Taps = require(tread.Server.Taps),
			Connections = require(tread.Server.Connections),
			State = require(tread.Step.State),
			states = {},
			viewers = {},
			byName = {},
			pool = nil,
			log = {},
			frames = {},
			rays = {},
			clients = {},
			failure = "",
			lyingTests = 0,
			lyingWaiting = 0,
			quiet = nil,
			rows = {},
		}

		local shared: any = Example.shared()
		local server: any = Example.server()
		server.bots = { rtt = RTT }
		server.antiEsp.lyingShare = BUDGET -- The whole slice, so its sleepers go first and its rays in one order
		if workers then
			server.relay.workers = workers
		end

		local Engine: any = require(tread.Step.Engine)
		local World: any = require(tread.Step.World)
		local Sequence: any = require(tread.Codec.Sequence)
		local layout: any = require(tread.Codec.Fields).compile(shared.fields)

		built.Slots.start(server.slots.reserve)
		built.Connections.start(server.rewind.rttSmoothing, server.bots)

		local world: any = World.new(
			shared.step,
			shared.rates.simulation,
			Engine.casts(shared.collision),
			shared.water,
			shared.rules,
			true
		)
		built.AntiEsp.start(
			{ shared = shared, server = server },
			world,
			built.states,
			function (origin: vector, direction: vector): boolean
				table.insert(built.rays, origin)
				table.insert(built.rays, direction)

				return walls.wall(origin, direction)
			end
		)

		--[[
		    Logs a block by its recipients' names, and each recipient's client
		    reads it
		--]]

		local function send(keys: { any }, data: buffer)
			table.insert(built.log, `block {label(keys)} {buffer.tostring(data)}`)

			local sequence: number = buffer.readu16(data, 0)
			for _, key: any in keys do
				local client: Client = built.clients[key]
				client.received[sequence] = true
				if client.newest == 0 or Sequence.difference(sequence, client.newest) > 0 then
					client.newest = sequence
				end
			end
		end

		--[[
		    Logs a withheld block by its recipients' names
		--]]

		local function sendWithheld(keys: { any }, data: buffer)
			table.insert(built.log, `withheld {label(keys)} {buffer.tostring(data)}`)
		end

		--[[
		    Anti-ESP's answers as a checked side's relay takes them: every
		    quiet row emptied, or each kept with its viewer's place for the
		    check of the round's asks
		--]]

		local function answers(list: { any }): any
			local taken: any = built.AntiEsp.answers(list)
			if emptied then
				return {
					kinds = taken.kinds,
					teams = taken.teams,
					visible = taken.visible,
					quiet = buffer.create(#list * ROW_BYTES),
				}
			end

			built.quiet = buffer.fromstring(buffer.tostring(taken.quiet))
			table.clear(built.rows)
			for index: number, viewer: any in list do
				built.rows[viewer.key] = (index - 1) * ROW_BYTES
			end

			return taken
		end

		--[[
		    Anti-ESP's verdict on an ask, logged, then checked on a checked side
		--]]

		local function isHidden(viewer: any, slot: number): boolean
			local hidden: boolean = built.AntiEsp.isHidden(viewer, slot)
			table.insert(built.log, `ask {names[viewer.key]} {slot} {hidden}`)

			if checks then
				checks.ask(built, viewer, slot)
			end

			return hidden
		end

		--[[
		    Each mark the workers hand in, checked on a checked side, then
		    logged at its call, before anti-ESP stamps its pair
		--]]

		local function asked(viewer: any, slots: { number }, count: number)
			if checks then
				checks.mark()
			end

			for index: number = 1, count do
				table.insert(built.log, `mark {names[viewer.key]} {slots[index]}`)
			end

			built.AntiEsp.asked(viewer, slots, count)
		end

		--[[
		    No viewer sends the relay any traffic
		--]]

		local function traffic(_: any): number
			return 0
		end

		built.Relay.start(
			{ shared = shared, server = server, layout = layout },
			send,
			sendWithheld,
			traffic,
			isHidden,
			checks and answers or built.AntiEsp.answers,
			asked
		)
		built.Taps.start({ layout = layout, wearing = built.Relay.wearing, reason = built.AntiEsp.reason })
		built.pool = made.made
		table.insert(sides, built)

		return built
	end

	scene = {
		random = generator(seed),
		names = names,
		walls = walls,
		sides = sides,
		everyone = {},
		corrupt = false,
		now = 0,
		add = add,
	}

	return scene
end

return AntiEspSides
