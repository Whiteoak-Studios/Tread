--[[
    The relay's own check: seeded layouts run through two private copies of
    the relay, one serial and one on workers, every send, withheld send, tap
    frame and query compared byte for byte after each run, the asks as sets
--]]

--!strict
local ServerScriptService = game:GetService("ServerScriptService")

local Config = require(ServerScriptService.Server.Config.RelayCheck)
local Copies = require(script.Copies)
local Events = require(script.Events)
local Records = require(script.Records)
local Seats = require(script.Seats)

local LAYOUTS: { [string]: Config.Layout } = require(ServerScriptService.Server.Config.RelayCheck).layouts
local SCHEDULE: { Config.Event } = require(ServerScriptService.Server.Config.RelayCheck).schedule

local MODULUS: number = 2 ^ 31 - 1 -- Park and Miller's generator, whose products stay exact in a double
local MULTIPLIER: number = 16807
local TURN: number = 2 * math.pi
local MODERATOR: string = "Moderator"
local SEPARATOR: string = "; "

-- The events that are calls into the relay, made in the window after their run; the rest come before theirs
local CALLS: { [string]: boolean } = {
	look = true,
	otherLook = true,
	invisible = true,
	visible = true,
	reveal = true,
	shotNear = true,
	near = true,
	far = true,
	revealAll = true,
	leave = true,
}

local Types = require(ServerScriptService.Server.Config.Types.RelayCheck)

export type Copy = Types.Copy
export type Summary = Types.Summary
type Generator = Types.Generator
type Settings = Types.Settings
type Record = Types.Record
type Step = Types.Step
type Plan = Types.Plan
type Side = Types.Side
type Part = Types.Part
type Check = Types.Check

local RelayCheck = {}

-- A seeded generator of numbers between 0 and 1
local function generator(seed: number): Generator
	local value: number = seed

	return function (): number
		value = value * MULTIPLIER % MODULUS

		return value / MODULUS
	end
end

-- A place on the ground in a square of a side around a center
local function within(random: Generator, center: vector, side: number): vector
	return center + vector.create((random() - 0.5) * side, 0, (random() - 0.5) * side)
end

-- A step at the end of a run's list of steps, the list made where there is none yet
local function stepAt(steps: { [number]: { Step } }, run: number, step: Step)
	local list: { Step } = steps[run] or {}
	steps[run] = list
	table.insert(list, step)
end

--[[
    A layout's plan: its seats drawn from its seed, a moderator last where
    it has one, its other bodies, and every event of the schedule and its
    spectate, each before its run or, for a call, in the window after it
--]]

function RelayCheck.plan(name: string): Plan
	local layout: Config.Layout? = LAYOUTS[name]
	if not layout then
		error(`RelayCheck.plan takes a layout's name, and no layout is named {name}`, 2)
	end

	local random: Generator = generator(layout.seed)
	local plan: Plan =
		{ name = name, layout = layout, seats = {}, bodies = {}, before = {}, after = {}, moderator = nil }

	for index: number = 1, layout.viewers do
		local at: vector = within(random, layout.center, layout.spread)
		table.insert(plan.seats, { name = `{name}{index}`, at = at, owned = true, facing = random() * TURN })
	end

	local others: number = layout.others or 0
	for _, kind: string in { "Sleeper", "Npc", "Body" } do
		local count: number? = nil
		if kind == "Sleeper" then
			count = layout.sleepers
		elseif kind == "Npc" then
			count = layout.npcs
		else
			count = layout.bodies
		end

		for _ = 1, count or 0 do
			table.insert(plan.bodies, { kind = kind, at = within(random, layout.center, others) })
		end
	end

	for _, event: Config.Event in SCHEDULE do
		local step: Step = { event = event.event, seat = event.viewer, other = event.other }
		if CALLS[event.event] then
			stepAt(plan.after, event.run, step)
		else
			stepAt(plan.before, event.run, step)
		end
	end

	-- A spectate starts and ends on the run after its call, as server:spectate's does
	local spot: vector? = layout.moderator
	local watch: number? = layout.watch
	local unwatch: number? = layout.unwatch
	if spot and watch and unwatch then
		table.insert(plan.seats, { name = MODERATOR, at = spot, owned = false, facing = 0 })
		local moderator: number = #plan.seats
		plan.moderator = moderator

		stepAt(plan.after, watch - 1, { event = "revealAll", seat = 1, other = nil })
		stepAt(plan.before, watch, { event = "watch", seat = moderator, other = 1 })
		stepAt(plan.after, unwatch - 1, { event = "revealAll", seat = moderator, other = nil })
		stepAt(plan.before, unwatch, { event = "unwatch", seat = moderator, other = nil })
	end

	return plan
end

--[[
    Compares what both copies sent, asked and tapped in a run and their
    answers after it, keeping a mismatch for each recipient's or viewer's
    list that differs in length or at its first entry that differs, and for
    each query that differs, each with its first differing byte. A viewer's
    asks are compared as a set, since the workers hand their marks in last
--]]

function RelayCheck.compare(layout: string, run: number, serial: Record, workers: Record, summary: Summary)
	local parts: { Part } = {
		{ name = "block to", serial = serial.blocks, workers = workers.blocks, set = false },
		{ name = "withheld block to", serial = serial.withheld, workers = workers.withheld, set = false },
		{ name = "ask from", serial = serial.asks, workers = workers.asks, set = true },
		{ name = "tap frame of", serial = serial.frames, workers = workers.frames, set = false },
	}

	for _, part in parts do
		for _, name: string in Records.namesOf(part.serial, part.workers) do
			local a: { string } = part.serial[name] or {}
			local b: { string } = part.workers[name] or {}
			local where: string = `{layout} run {run}, {part.name} {name}`
			if part.set then
				a = Records.sorted(a)
				b = Records.sorted(b)
			end

			if #a ~= #b then
				Records.keep(summary, `{where}: {#a} serially and {#b} on the workers`)
			end

			for index: number = 1, math.min(#a, #b) do
				local why: string? = Records.differ(`{where} {index}`, a[index], b[index])
				if why then
					Records.keep(summary, why)
					break
				end
			end
		end
	end

	for _, what: string in Records.namesOf(serial.queries, workers.queries) do
		local why: string? =
			Records.differ(`{layout} run {run}, {what}`, serial.queries[what] or "", workers.queries[what] or "")
		if why then
			Records.keep(summary, why)
		end
	end
end

--[[
    Runs one layout's plan through both copies, started alike on the
    settings: copy A serially, copy B on its workers once all are ready,
    each of B's rounds brought in once wait has passed and its finish
    answers true, inside the timeout. Every call between runs goes into
    both in B's window. Gives what the runs reached and every mismatch
--]]

function RelayCheck.check(plan: Plan, serialCopy: Copy, workersCopy: Copy, settings: Settings, wait: () -> ()): Summary
	local layout: Config.Layout = plan.layout
	local summary: Summary = {
		layout = plan.name,
		runs = 0,
		blocks = 0,
		withheld = 0,
		frames = 0,
		asks = 0,
		reveals = 0,
		hides = 0,
		held = 0,
		calls = {},
		mismatches = {},
		found = 0,
	}

	local serial: Side = { copy = serialCopy, record = Records.record() }
	local workers: Side = { copy = workersCopy, record = Records.record() }
	local check: Check = {
		plan = plan,
		layout = layout,
		settings = settings,
		wait = wait,
		summary = summary,
		serial = serial,
		workers = workers,
		sides = { serial, workers },
		names = {},
		hidden = {},
		traffic = {},
		clients = {},
		states = {},
		commands = {},
		viewers = {},
		seated = {},
		everyone = {},
		top = 0,
		tick = 0,
		random = generator(layout.seed),
		scratch = serialCopy.Block.new(),
	}

	Copies.start(check)
	if not Copies.ready(check) then
		return summary
	end

	Seats.seat(check)

	for run: number = 1, layout.runs do
		for _, step: Step in plan.before[run] or {} do
			Events.before(check, step)
		end

		if run % layout.shuffle == 1 then
			Events.shuffle(check)
		end

		Seats.move(check)

		check.tick += 1
		serial.record = Records.record()
		workers.record = Records.record()

		local serialRan: boolean, serialError: any =
			pcall(serial.copy.Relay.run, check.tick, check.viewers, check.states, check.commands)
		if serial.copy.Taps.observing then
			serial.copy.Taps.finish(check.tick)
		end

		local workersRan: boolean, workersError: any =
			pcall(workers.copy.Relay.run, check.tick, check.viewers, check.states, check.commands)

		for _, step: Step in plan.after[run] or {} do
			Events.after(check, step)
		end

		local missed: string? = nil
		if workersRan then
			missed = Copies.land(check)
		end

		if not (serialRan and workersRan) or missed then
			local thrown: string = `serially {serialError or "none"}, on the workers {workersError or missed}`
			Records.keep(summary, `{plan.name} run {run}: a run threw or a round never landed, {thrown}`)
			return summary
		end

		if workers.copy.Taps.observing then
			workers.copy.Taps.finish(check.tick)
		end

		for _, side: Side in check.sides do
			Records.query(side, check.everyone, check.names, check.top)
		end

		RelayCheck.compare(plan.name, run, serial.record, workers.record, summary)
		summary.runs = run

		local _, _, _, held: number = serial.copy.Relay.counts()
		summary.held = held

		Seats.acknowledge(check)
	end

	return summary
end

--[[
    A layout's line for the report: what its runs compared, the calls made,
    and every mismatch kept
--]]

function RelayCheck.line(summary: Summary, seconds: number): string
	local calls: { string } = {}
	for member: string, count: number in summary.calls do
		table.insert(calls, `{member} {count}`)
	end

	table.sort(calls)

	local reached: string = `{summary.blocks} blocks, {summary.withheld} withheld blocks, {summary.frames} tap frames`
	local crossed: string = `{summary.asks} asks, {summary.reveals} reveals, {summary.hides} hides`
	local capped: string = `{summary.held} held outside a crowd cap`
	local head: string =
		`RelayCheck {summary.layout}: {summary.runs} runs in {string.format("%.1f", seconds)} s, {reached}, {crossed}, {capped}`
	local parts: { string } = { head, `calls {table.concat(calls, ", ")}`, `{summary.found} mismatches` }

	for _, mismatch: string in summary.mismatches do
		table.insert(parts, mismatch)
	end

	return table.concat(parts, SEPARATOR)
end

return RelayCheck
