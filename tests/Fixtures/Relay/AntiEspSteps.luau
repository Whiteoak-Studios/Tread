--[[
    What every side of the relay's anti-ESP worker cases does alike: its
    viewers, teams and taps, each step's moves, walls, slice, rounds in the
    quiet case and acknowledgments, and the reading of two sides' records
--]]

--!strict
local AntiEspSides = require("./AntiEspSides")
local Environment = require("../../Environment")
local Twins = require("../AntiEsp/Twins")

local EXAMPLE: string = "tests/Fixtures/Config/Example.luau"
local CONSTANTS: string = "src/Constants.luau"
local TICK_SLACK: number = 1e-9 -- Ticks a slice's time times the rate may fall short of its tick and still be in it
local RATE: number = Environment.load(EXAMPLE).shared().rates.simulation -- The example's ticks a second
local MASK_BITS: number = Environment.load(CONSTANTS).ACK_MASK_BITS -- The sequences an acknowledgment's mask covers
local WRAP: number = Environment.load(CONSTANTS).U16_VALUES -- Where a relay sequence wraps
local BUDGET: number = AntiEspSides.budget -- Seconds a slice may take, more than every due test needs
local STEP: number = 4 -- Studs a body may move along each axis a step
local DELAYS: { number } = { 0.05, 0.1, 0.4 } -- Seconds from one slice to the next, the last past the fail-open time
local SLICE_CHANCE: number = 0.7 -- A step's chance of a slice before its run, so some runs share a round
local STARVED_CHANCE: number = 0.3 -- A slice's chance of no time to test, so hidden pairs go untested and fail open
local STARVED: number = 0
local RED: number = 1
local BLUE: number = 2
local NEAR: number = 60 -- The render distance a call in a window sets

-- What a wall answers: every ray blocked, or some by where they end, in the modes a step picks from
local SOLID: number = Twins.solid
local PATTERNS: number = 4 -- The modes a step picks from, the last two both the pattern
local OFFSETS: number = Twins.offsets

type Client = AntiEspSides.Client
type Generator = AntiEspSides.Generator
type Scene = AntiEspSides.Scene
type Side = AntiEspSides.Side

-- The steps the quiet case takes its window's calls and its rounds' paths in, from its own step constants
export type Plan = {
	team: number,
	unteam: number,
	window: number,
	leave: number,
	mixed: number,
	fail: number,
	drop: number,
	lateDrop: number,
}

local AntiEspSteps = {}

--[[
    A bot viewer on every side with the same key, at a place in the list,
    standing on the body in its slot when it owns one
--]]

function AntiEspSteps.join(scene: Scene, name: string, at: vector, slot: number?, place: number?): any
	local key: { Name: string } = { Name = name }
	scene.names[key] = name
	table.insert(scene.everyone, key)

	for _, built: Side in scene.sides do
		built.Connections.add(key)
		built.clients[key] = { newest = 0, received = {} }

		local viewer: any =
			{ key = key, slot = slot, position = at, acknowledged = 0, received = 0, target = nil, look = nil }
		built.byName[name] = viewer
		table.insert(built.viewers, place or #built.viewers + 1, viewer)
	end

	return key
end

--[[
    Gives the first four players their teams on every side, two red and two
    blue, and taps Player2's frames, its withheld ones too, and the
    moderator's into each side's
--]]

function AntiEspSteps.tap(scene: Scene)
	for _, built: Side in scene.sides do
		built.AntiEsp.setTeam(built.byName.Player1.slot, RED)
		built.AntiEsp.setTeam(built.byName.Player2.slot, RED)
		built.AntiEsp.setTeam(built.byName.Player3.slot, BLUE)
		built.AntiEsp.setTeam(built.byName.Player4.slot, BLUE)

		--[[
		    Keeps a frame a tap gives as the side's
		--]]

		local function sink(_: number, data: buffer)
			table.insert(built.frames, buffer.tostring(data))
		end

		built.Taps.observe(built.byName.Player2.key, sink)
		built.Taps.observe(built.byName.Moderator.key, sink)
		built.Taps.observeWithheld(built.byName.Player2.key, sink)
	end
end

--[[
    Every player moves alike on every side, its viewer standing where it
    does, and each side's record of the step starts afresh. Gives the
    highest slot the first side holds a body in
--]]

function AntiEspSteps.walk(scene: Scene): number
	local serial: Side = scene.sides[1]
	local random: Generator = scene.random
	local top: number = 0

	local moves: { [number]: vector } = {}
	for slot: number in serial.states do
		local _, entry: any = serial.Slots.get(slot)
		top = math.max(top, slot)
		if entry and entry.kind == "Player" then
			moves[slot] = vector.create((random() - 0.5) * 2 * STEP, 0, (random() - 0.5) * 2 * STEP)
		end
	end

	for _, built: Side in scene.sides do
		for slot: number, move: vector in moves do
			built.states[slot].position += move
			built.AntiEsp.moved(slot)
		end

		for _, viewer: any in built.viewers do
			local slot: number? = viewer.slot
			if slot ~= nil and built.states[slot] then
				viewer.position = built.states[slot].position
			end
		end

		built.log = {}
		built.frames = {}
		built.rays = {}
		built.failure = ""
		built.quiet = nil
		table.clear(built.rows)
	end

	return top
end

--[[
    Walls and a slice, alike on every side, or none so two runs share a
    round: the wall's mode and offset drawn, solid on the walled steps,
    then a slice drawn, starved of time by chance, on the walls' last step
    past the fail-open time
--]]

function AntiEspSteps.slice(scene: Scene, step: number, walledFrom: number, walledUntil: number)
	local random: Generator = scene.random
	local walls: Twins.Walls = scene.walls
	walls.mode = math.floor(random() * PATTERNS)
	walls.offset = math.floor(random() * OFFSETS)
	if step >= walledFrom and step <= walledUntil then
		walls.mode = SOLID
	end

	-- The walls' last step starves its slice past the fail-open time, so the hidden pairs fail open
	if random() < SLICE_CHANCE or step == walledUntil then
		scene.now += DELAYS[math.floor(random() * #DELAYS) + 1]

		local budget: number = BUDGET
		if random() < STARVED_CHANCE then
			budget = STARVED
		end

		if step == walledUntil then
			scene.now += DELAYS[#DELAYS]
			budget = STARVED
		end

		-- On the simulation tick its time falls in, which a near hidden pair's recheck waits for
		local now: number = scene.now
		local tick: number = math.floor(now * RATE + TICK_SLACK)
		for _, built: Side in scene.sides do
			built.AntiEsp.run(budget, now, tick)
		end
	end
end

--[[
    What a step's window holds on a side of the quiet case: anti-ESP's
    mutators and the relay's calls, queued while a round is out
--]]

local function window(built: Side, step: number, plan: Plan)
	local byName: { [string]: any } = built.byName
	if step == plan.team then
		built.AntiEsp.setTeam(byName.Player5.slot, RED)
	elseif step == plan.unteam then
		built.AntiEsp.setTeam(byName.Player5.slot, nil)
	elseif step == plan.window then
		built.AntiEsp.moved(byName.Player6.slot)
		built.Relay.reveal(byName.Player6.slot)
		built.Relay.setDistance(byName.Player3.key, NEAR)
		built.Relay.shotNear(byName.Player4.key, byName.Player6.slot)
	elseif step == plan.leave then
		built.AntiEsp.leave(byName.Player7.key)
		built.Relay.remove(byName.Player7.key)
	end
end

--[[
    One step's rounds on the quiet case's sides, each failure kept as its
    side's: the serial run and its window, then each worker side's run with
    its window queued while its round is out, then its finish or its drop.
    Then the mixed step's workers back on, the leaver out of every list,
    and each side's taps finished and lying counts read
--]]

function AntiEspSteps.round(scene: Scene, serial: Side, onWorkers: { Side }, step: number, plan: Plan)
	-- The serial run, then its window's calls as calls made after it
	local ran: boolean, thrown: any = pcall(serial.Relay.run, step, serial.viewers, serial.states, {})
	if not ran then
		serial.failure = `{thrown}`
	end

	window(serial, step, plan)

	-- Each worker side's run, its window's calls queued while its round is out, then its finish or its drop
	scene.corrupt = step == plan.fail
	for _, built: Side in onWorkers do
		ran, thrown = pcall(built.Relay.run, step, built.viewers, built.states, {})
		if ran then
			built.AntiEsp.hold()
			window(built, step, plan)

			if step == plan.drop then
				built.pool:deliver()
				built.Relay.drop()
			elseif step == plan.lateDrop then
				built.Relay.drop()
			else
				built.pool:deliver()
				ran, thrown = pcall(built.Relay.finish)
				if ran and thrown ~= true then
					thrown = "its round was still out after its delivery"
					ran = false
				end
			end

			built.AntiEsp.release()
		else
			window(built, step, plan)
		end

		if not ran then
			built.failure = `{thrown}`
		end
	end

	scene.corrupt = false
	if step == plan.mixed then
		for _, built: Side in onWorkers do
			built.Relay.useWorkers(true)
		end
	elseif step == plan.leave then
		for _, built: Side in scene.sides do
			table.remove(built.viewers, table.find(built.viewers, built.byName.Player7))
		end
	end

	for _, built: Side in scene.sides do
		if built.Taps.observing then
			built.Taps.finish(step)
		end

		local lyingTests: number, lyingWaiting: number = built.AntiEsp.lying()
		built.lyingTests = lyingTests
		built.lyingWaiting = lyingWaiting
	end
end

--[[
    Each client's acknowledgment of everything it read, which every side
    takes in the next run
--]]

function AntiEspSteps.acknowledge(scene: Scene)
	for _, built: Side in scene.sides do
		for _, viewer: any in built.viewers do
			local client: Client = built.clients[viewer.key]
			local mask: number = 0
			for back: number = 1, MASK_BITS do
				if client.received[(client.newest - back) % WRAP] then
					mask += 2 ^ (back - 1)
				end
			end

			viewer.acknowledged = client.newest
			viewer.received = mask
		end
	end
end

--[[
    A side's log as another's gives it: in each viewer's run of asks, those
    the side marked taken out and put back after the run's other asks as
    marks, in the same order, and every other line as it is
--]]

function AntiEspSteps.withMarks(reference: { string }, marking: { string }): { string }
	local marked: { [string]: boolean } = {}
	for _, line: string in marking do
		local name: string?, slot: string? = string.match(line, "^mark (%S+) (%d+)$")
		if name then
			marked[`{name} {slot}`] = true
		end
	end

	local expected: { string } = {}
	local held: { string } = {}
	local asker: string? = nil

	for _, line: string in reference do
		local name: string?, slot: string? = string.match(line, "^ask (%S+) (%d+) ")
		if name ~= asker then
			table.move(held, 1, #held, #expected + 1, expected)
			table.clear(held)
			asker = name
		end

		if name and marked[`{name} {slot}`] then
			table.insert(held, `mark {name} {slot}`)
		else
			table.insert(expected, line)
		end
	end

	table.move(held, 1, #held, #expected + 1, expected)

	return expected
end

--[[
    The answers' four buffers as one string, to tell whether two exports
    are the same
--]]

function AntiEspSteps.bytesOf(answers: any): string
	local kinds: string, teams: string = buffer.tostring(answers.kinds), buffer.tostring(answers.teams)

	return `{kinds}{teams}{buffer.tostring(answers.visible)}{buffer.tostring(answers.quiet)}`
end

return AntiEspSteps
