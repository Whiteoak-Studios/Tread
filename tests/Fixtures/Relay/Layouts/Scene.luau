--[[
    What every relay layout runs on: its seeded draws, a harness that keeps
    every block it sends for the digest, viewers, hides and moves, and each
    run read into the layout's totals and, at its end, its digest
--]]

--!strict
local serde = require("@lune/serde")

local Environment = require("../../../Environment")
local Types = require("../Config/Types/Layouts")
local Workers = require("./Workers")

local HARNESS: string = "tests/Fixtures/Relay/Harness.luau"
local MODULUS: number = 2 ^ 31 - 1 -- Park and Miller's generator, whose products stay exact in a double
local MULTIPLIER: number = 16807
local KEYFRAMES: number = 10 -- Every this many runs each viewer's keyframe joins the digest
local FULL: number = 1000 -- The example's relevancy.leave, every other viewer's distance
local FIGHT_TURN: number = 0.3 -- Radians a body may turn either way a run

type Result = Types.Result

export type Generator = () -> number

-- What one layout keeps while it runs
export type Layout = {
	Harness: any,
	harness: any,
	pool: { [string]: any }?, -- The override the relay's workers were made by, which counts where watchers went
	workers: number, -- The relay's workers, 0 in process
	clients: { any },
	names: { [any]: string },
	parts: { string },
	result: Result,
}

local Scene = {}

Scene.FULL = FULL

-- A seeded generator of numbers between 0 and 1
function Scene.generator(seed: number): Generator
	local value: number = seed

	return function (): number
		value = value * MULTIPLIER % MODULUS

		return value / MODULUS
	end
end

-- A place in a square of a side around a center, on the ground
function Scene.within(random: Generator, center: vector, side: number): vector
	return center + vector.create((random() - 0.5) * side, 0, (random() - 0.5) * side)
end

-- The look of a facing, a unit vector on the ground
local function lookOf(facing: number): vector
	return vector.create(-math.sin(facing), 0, -math.cos(facing))
end
Scene.lookOf = lookOf

-- The names of a send's recipients, in the order the relay listed them
local function label(layout: Layout, keys: { any }): string
	local names: { string } = {}
	for index: number, key: any in keys do
		names[index] = layout.names[key]
	end

	return table.concat(names, ",")
end

-- One part of the digest, its bytes behind their length so no two parts run together
local function add(layout: Layout, kind: string, name: string, data: buffer)
	table.insert(layout.parts, `{kind} {name} {buffer.len(data)} {buffer.tostring(data)}`)
end
Scene.add = add

--[[
    A layout's harness, in process or with that many workers, its tables
    changed by tweak first when given, with every block and withheld block
    it sends kept in order with its recipients' names
--]]

function Scene.begin(workers: number?, tweak: ((shared: any, server: any) -> ())?): Layout
	local Harness: any
	local pool: { [string]: any }? = nil
	if workers then
		Harness, pool = Workers.harness()
	else
		Harness = Environment.load(HARNESS)
	end

	local harness: any = Harness.new(nil, tweak, workers)

	local layout: Layout = {
		Harness = Harness,
		harness = harness,
		pool = pool,
		workers = workers or 0,
		clients = {},
		names = {},
		parts = {},
		result = {
			digest = "",
			reveals = 0,
			hides = 0,
			changes = 0,
			footsteps = 0,
			withheld = 0,
			frames = 0,
			jumped = 0,
			stale = 0,
			worked = 0,
			split = 0,
			rest = 0,
			reads = 0,
		},
	}

	harness._deliver = function (self: any, keys: { any }, data: buffer)
		add(layout, "block", label(layout, keys), data)
		Harness._deliver(self, keys, data)
	end

	harness._withhold = function (self: any, keys: { any }, data: buffer)
		add(layout, "withheld", label(layout, keys), data)
		Harness._withhold(self, keys, data)
	end

	return layout
end

-- A viewer, named for the digest, with a player body of its own at a place when owned
function Scene.join(layout: Layout, name: string, at: vector, owned: boolean): any
	local client: any = layout.harness:viewer(name)
	layout.names[client.viewer.key] = name
	table.insert(layout.clients, client)

	client.viewer.position = at
	if owned then
		client.viewer.slot = layout.harness:spawn("Player", at)
	end

	return client
end

-- Hides a share of the other viewers' bodies from each viewer, and shows the rest
function Scene.shuffle(layout: Layout, random: Generator, share: number)
	for _, client: any in layout.clients do
		for _, other: any in layout.clients do
			local slot: number? = other.viewer.slot
			if other ~= client and slot ~= nil then
				layout.harness:hide(client, slot, random() < share)
			end
		end
	end
end

-- Keeps each owned viewer where its body stands, looking where it faces
function Scene.follow(layout: Layout)
	for _, client: any in layout.clients do
		local slot: number? = client.viewer.slot
		if slot ~= nil then
			local state: any = layout.harness.states[slot]
			client.viewer.position = state.position
			client.viewer.look = lookOf(state.facing)
		end
	end
end

-- One relay run, its reads added to the totals and, every KEYFRAMES runs, each viewer's keyframe to the digest
function Scene.step(layout: Layout, run: number)
	layout.harness:run()

	local result: Result = layout.result
	for _, client: any in layout.clients do
		local seen: any = client.seen
		result.reveals += #seen.reveals
		result.hides += #seen.hides
		result.changes += #seen.changes
		result.footsteps += #seen.footsteps
		result.withheld += #seen.withheld
	end

	if run % KEYFRAMES == 0 then
		for _, client: any in layout.clients do
			add(layout, "keyframe", layout.names[client.viewer.key], layout.Harness.Relay.keyframe(client.viewer.key))
		end
	end
end

-- The layout's digest, with the relay's running counts last, and the workers that ran a round
function Scene.finish(layout: Layout): Result
	local sent: number, cut: number, _, rest: number = layout.Harness.Relay.counts()
	table.insert(layout.parts, `counts {sent} {cut}`)
	layout.result.digest = serde.hash("sha256", table.concat(layout.parts, "\n"))
	layout.result.rest = rest
	layout.result.reads = layout.harness.reads

	local pool: any = layout.harness.pool
	if pool then
		for worker: number = 1, layout.workers do
			local started: number = pool:times(worker)
			if started ~= 0 then
				layout.result.worked += 1
			end
		end
	end

	local override: { [string]: any }? = layout.pool
	if override then
		layout.result.split = override.split
	end

	return layout.result
end

-- The pairs a layout's clients draw whose body is past relevancy.leave from them or gone from the states
function Scene.farDrawn(layout: Layout): number
	local count: number = 0

	for _, client: any in layout.clients do
		for slot: number in client.drawn do
			local state: any = layout.harness.states[slot]
			if state == nil or vector.magnitude(state.position - client.viewer.position) > FULL then
				count += 1
			end
		end
	end

	return count
end

-- Moves every owned body by a step up to a length along each axis, turns it, and now and then jumps it
function Scene.scuffle(layout: Layout, random: Generator, length: number, jump: number)
	for _, client: any in layout.clients do
		local slot: number? = client.viewer.slot
		if slot ~= nil then
			local state: any = layout.harness.states[slot]
			state.position += vector.create((random() - 0.5) * 2 * length, 0, (random() - 0.5) * 2 * length)
			state.facing += (random() - 0.5) * 2 * FIGHT_TURN

			if random() < jump then
				state.jumps = (state.jumps + 1) % 4
			end
		end
	end
end

return Scene
