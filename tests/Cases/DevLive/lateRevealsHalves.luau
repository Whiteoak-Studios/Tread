--[[
    LateRevealsHalves runs G8's load as booted, in process, its probe and
    levers line made with every lever as the server started them, then a
    calibration, listed outside Run all, its report whole
--]]

--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local task = require("@lune/task")

local Harness = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local NAME: string = "LateRevealsHalves"
local BEFORE: string = "LateReveals" -- The run listed just above it, which stays in Run all's queue
local SCENARIO: string = "dev/Server/Scenarios/LateRevealsHalves.luau"
local LEVERS: string = "dev/Server/Bots/Levers.luau"
local RUN: string = "dev/Server/Bots/Run.luau"
local NAME_BYTES: number = 32 -- The run event's name, string(1..32) in dev/Schemas/Dev.volt
local SECONDS_A_MINUTE: number = 60
local LOAD: string = "G8"
local HALF: string = "booted" -- The half the run asks for
local BOOTED: string = "G8/booted" -- And its name, as its lines carry it
local WORKERS: number = 4 -- The relay workers the stand-in server started
local RELAY_BUDGET: number = 0.005 -- Its frame caps, the dev place's: seconds a relay run may take
local UNDER_LOAD_RUNS: number = 20 -- Relay runs in a row over that budget before the far band halves
local UNDER_LOAD_SCALE: number = 0.5
local UNDER_LOAD: string = "20/0.5" -- The far rate under load as runs/scale
local FAILURE: string = "a stand-in failure"
local THROW: string = "a stand-in throw"
local STOPPED: string = "the calibration stopped: a stand-in stop" -- What the stand-in calibration gives when it can't
local AFTER: string = `Bots {LOAD} calibration after the run: ` -- The head of the run's last line
local HALF_EVENT: string = "^half (%S+)$" -- What the stand-in run adds to the events as a half is asked for
local VERDICT: string = `Runner PASS {NAME}: passed`

-- What the stand-in calibration times, a live server's line
local CALIBRATION: string = "native loop µs a pass of 1024 B p50/p95 10.879/12.672; Blockcast µs a cast p50/p95 "
	.. "1.481/1.609; 400 samples each over 0.766 s at 130.59 Heartbeats a second"

-- The bytes of each line the halves printed a seed in Studio, less what each half's name adds to G8, the larger of
-- two halves' where they differ and by seed where seeds do, and a live plain G8 run's for the lines no half keeps
local SIZES = {
	calibration = 178,
	start = 149,
	mode = 138, -- The Studio line's 109 and "; split off, relay clocks off", the longest its split and clocks print
	server = { 283, 282, 284 },
	heartbeat = { 444, 444, 443 },
	pooled = 175, -- At its most: three-digit ms, 36,000 Heartbeats, 12,000 deferred and 6,000 fallbacks
	tick = 303,
	counts = 240,
	floors = 558, -- G4's line at its most, worked from its format: 7-digit cuts, all 150 viewers left 2,400 times
	clocks = { 995, 996, 996 },
	city = 235,
	map = 236,
	byPoint = { 747, 754, 750 },
	probe = { 901, 901, 899 }, -- The Studio lines and "; sent set 5400 of 5400 apart", 9 viewers' 600 checks each
	summary = 3095, -- The live 3,008 and the 87 B of upstreamBytes and botUpstreamBytes at four-digit rates
	byDistance = 1000, -- The line by distance, at the most the probe may print it
	timing = 1400, -- The reveal timing line at its most with the always-sent samples
}

local FROM: string = "4096.50" -- Studs the half's real player stood from the load's point, and walked, as its line prints
local WALKED: string = "10800.00"

-- A call the stand-in run was asked for: its member, the load, timing, mode, probe and half, with relay.budget and the
-- far rate under load as they stood then
type Asked = {
	member: string,
	load: string,
	timing: any,
	workers: boolean?,
	probe: any,
	half: string?,
	budget: number?,
	underLoad: string?,
}

-- What the stand-in run gives a half, or throws
type Answer = (half: string?) -> (boolean, string)

type Mounted = {
	scenario: any,
	Levers: any,
	started: string, -- The levers' line as the stand-in server booted them, before the run
	asked: { Asked },
	events: { string }, -- Each line the scenario printed and each half asked for, as half <name>, in order
	require: (target: any) -> any,
	server: any,
	shared: any,
}

-- One line a run prints and whether the half's report and a plain G8 run's keep it, by the run's name
type Line = { text: string, kept: { [string]: boolean } }

-- One case of the run going wrong: what the run answers and the result it reads
type Variant = {
	kind: string,
	answer: Answer,
	said: string,
}

-- The far rate under load as runs/scale, nil while off
local function underLoadOf(Relay: any): string?
	local underLoad: any = Relay.underLoad()
	if underLoad == nil then
		return nil
	end

	return `{underLoad.runs}/{underLoad.scale}`
end

-- A half's line from a stand-in run that drove and cleaned up
local function drove(half: string?): string
	return `Bots {LOAD}/{half}: drove and cleaned up`
end

local function driving(half: string?): (boolean, string)
	return true, drove(half)
end

-- A stand-in run that fails the half named and drives the others
local function failing(failed: string): Answer
	return function (half: string?): (boolean, string)
		if half == failed then
			return false, `Bots {LOAD}/{half}: {FAILURE}`
		end

		return driving(half)
	end
end

-- A stand-in run that throws in the half named and drives the others
local function throwing(thrown: string): Answer
	return function (half: string?): (boolean, string)
		if half == thrown then
			error(THROW, 0)
		end

		return driving(half)
	end
end

-- The real Run's name for a run, from a game of its own whose dev game and fleet stand in, since requiring them starts
-- the dev game's server
local function runNamer(): (name: string, distance: number?, workers: boolean?, half: string?) -> string
	local loaded: Harness.Loaded = Harness.load()
	local server: any = loaded.game:GetService("ServerScriptService").Server
	local results: { [any]: any } = { [server.Game] = {}, [server.Bots.Fleet] = {} }

	return Kit.loader(loaded.game, { [server.Bots.Run] = RUN }, results, loaded.require)(server.Bots.Run).runName
end

--[[
    Mounts LateRevealsHalves in a scope whose print keeps each line, over
    the real levers on a started relay with the dev place's frame caps on,
    a stand-in dev game whose server started 4 relay workers, a stand-in
    Reveals whose probe is a fresh table naming its half, its baseline and
    the levers' line as it was made, a stand-in calibration that times the
    server when calibrated and stops otherwise, and a stand-in bot run,
    which keeps each call and answers it as the answer given says
--]]

local function mount(
	answer: Answer,
	runName: (string, number?, boolean?, string?) -> string,
	calibrated: boolean
): Mounted
	local loaded: Harness.Loaded = Harness.load()
	local dataModel: any = loaded.game
	local scripts: any = dataModel:GetService("ServerScriptService")
	local server: any = scripts.Server
	local packages: any = dataModel:GetService("ReplicatedStorage").Packages
	local Relay: any = loaded.require(packages.Tread.Server.Relay)
	local asked: { Asked } = {}
	local events: { string } = {}

	-- The relay started on the Example's tables, whose bands the stand-in server takes as its own, so its bands lever
	-- reads on
	loaded.require(scripts.Fixtures.Relay.Harness).new()
	local bands: { any }, edges: { any } = Relay.bands()

	local settings: any = {
		relay = { workers = WORKERS, clocks = true, changes = true, budget = RELAY_BUDGET },
		tiers = { bands = bands, edges = edges, underLoad = { runs = UNDER_LOAD_RUNS, scale = UNDER_LOAD_SCALE } },
	}

	local function record(member: string, load: string, timing: any, workers: boolean?, probe: any, half: string?)
		table.insert(asked, {
			member = member,
			load = load,
			timing = timing,
			workers = workers,
			probe = probe,
			half = half,
			budget = Relay.budget(),
			underLoad = underLoadOf(Relay),
		})

		table.insert(events, `half {runName(load, nil, workers, half)}`)
	end

	local run: any = {
		runName = runName,

		workers = function (): number
			return WORKERS
		end,

		run = function (load: string, timing: any, probe: any): (boolean, string)
			record("run", load, timing, nil, probe, nil)

			return answer(nil)
		end,

		runWorkers = function (
			load: string,
			timing: any,
			workers: boolean,
			probe: any,
			half: string?
		): (boolean, string)
			record("runWorkers", load, timing, workers, probe, half)

			return answer(half)
		end,
	}

	local stand: any = {
		get = function (): (any, any, any)
			return {}, {}, settings
		end,
	}

	local calibration: any = {
		run = function (): (boolean, string)
			if calibrated then
				return true, CALIBRATION
			end

			return false, STOPPED
		end,
	}

	local results: { [any]: any } =
		{ [server.Bots.Run] = run, [server.Game] = stand, [server.Calibration] = calibration }
	local load: (target: any) -> any = Kit.loader(dataModel, { [server.Bots.Levers] = LEVERS }, results, loaded.require)

	results[server.Reveals] = {
		probe = function (name: string?, baseline: boolean?): any
			return {
				name = name,
				baseline = baseline,
				levers = load(server.Bots.Levers).line(),
				start = function () end,
				stop = function (): string
					return ""
				end,
			}
		end,
	}

	local scope: { [string]: any } = {
		game = dataModel,
		script = server.Scenarios[NAME],
		require = load,
		task = task,

		print = function (line: string)
			table.insert(events, line)
		end,
	}

	-- As the dev server starts them, the relay's budget before the far rate under load that needs it
	Relay.setBudget(settings.relay.budget)
	Relay.setUnderLoad(settings.tiers.underLoad)

	local Levers: any = load(server.Bots.Levers)
	local started: string = Levers.line()

	return {
		scenario = luau.load(fs.readFile(SCENARIO), { debugName = SCENARIO, environment = scope })(),
		Levers = Levers,
		started = started,
		asked = asked,
		events = events,
		require = loaded.require,
		server = server,
		shared = dataModel:GetService("ReplicatedStorage").Shared,
	}
end

--[[
    Why the half a run asked for reads wrong, nil when it reads right: one
    call, through runWorkers of G8 in process, with a probe of its own
    named by its half, kept its always-sent samples and made with every
    lever as the server booted them, the frame caps on as booted, and the
    levers as they started once the run is over
--]]

local function wrongHalves(mounted: Mounted): string?
	local full: any = mounted.require(mounted.server.Config.Reveals).full

	for index: number, call: Asked in mounted.asked do
		if index > 1 then
			return `it asked for {#mounted.asked} halves, past its one`
		elseif call.member ~= "runWorkers" or call.load ~= LOAD or call.timing ~= full or call.workers ~= false then
			return `half {index} was {call.member} of {call.load} with workers {call.workers}`
		elseif call.half ~= HALF or call.probe.name ~= BOOTED then
			return `half {index} was named {call.half} with a probe named {call.probe.name}, not {BOOTED}`
		elseif call.probe.baseline == false then
			return `{BOOTED}'s probe left out the always-sent samples`
		elseif call.probe.levers ~= mounted.started then
			return `{BOOTED}'s probe was made with the levers {call.probe.levers}, not {mounted.started}`
		elseif call.budget ~= RELAY_BUDGET or call.underLoad ~= UNDER_LOAD then
			return `{BOOTED} ran with relay.budget {call.budget} and the far rate {call.underLoad}`
		end
	end

	local after: string = mounted.Levers.line()
	if after ~= mounted.started then
		return `it left the levers {after}, not {mounted.started}`
	end

	return nil
end

-- A line of a run at a size, its head filled out with x
local function fill(head: string, size: number): string
	return `{head}{string.rep("x", size - #head)}`
end

-- A line and whether the half's report and a plain G8 run's keep it
local function line(text: string, booted: boolean, plain: boolean): Line
	return { text = text, kept = { [BOOTED] = booted, [LOAD] = plain } }
end

--[[
    Every line a G8 run of that name prints, its calibration then each
    seed's in the order they arrive, at the half's sizes grown by what the
    name adds to G8, with the line by distance and the reveal timing at
    their most. A plain run prints no real player's line, and its
    per-second and per-episode lines and its G4 line are left out of every
    report
--]]

local function runLines(name: string, seeds: { number }): { Line }
	local grow: number = #name - #LOAD
	local lines: { Line } = { line(fill(`Bots {name} calibration: `, SIZES.calibration + grow), true, true) }

	for _, seed: number in seeds do
		local label: string = `Bots {name} seed {seed}`
		local walked: string = `{FROM} studs from the load's point as the window opened, {WALKED} walked in it`
		local probe: string = `{label} probe: {name}: `

		local seedLines: { Line } = {
			line(fill(`{label}: starting with 1 real players in, `, SIZES.start + grow), true, true),
			line(fill(`{label} mode: `, SIZES.mode + grow), true, true),
			line(`{label} second 1: real players 1, viewers \{}, stats \{}`, false, false),
			line(fill(`{label} server: `, SIZES.server[seed] + grow), true, true),
			line(
				fill(`{label} Tread ms a Heartbeat by its place in the tick, `, SIZES.heartbeat[seed] + grow),
				false,
				true
			),
			line(fill(`{label} Tread ms a Heartbeat over every Heartbeat, `, SIZES.pooled + grow), false, true),
			line(fill(`{label} Tread tick stages a tick, `, SIZES.tick + grow), true, true),
			line(fill(`{label} counts, `, SIZES.counts + grow), true, true),
			line(fill(`{label} floors, upstream and stuck: `, SIZES.floors + grow), false, false),
			line(`{label} real player: {walked}`, true, false),
			line(fill(`{label} relay clocks, `, SIZES.clocks[seed] + grow), false, true),
			line(fill(`{label} group city: `, SIZES.city + grow), false, true),
			line(fill(`{label} group map: `, SIZES.map + grow), false, true),
			line("G8 body lenient late reveal: Bot1 sees Bot2 412.5 studs away for 2 relay ticks", false, false),
			line(fill(`{name} late reveals by the point that opened them: `, SIZES.byPoint[seed] + grow), true, true),
			line(fill(`{name} body lenient late reveals by distance, length and end: `, SIZES.byDistance), true, true),
			line(fill(`{name} reveal timing, real players 1: `, SIZES.timing), true, true),
			line(fill(probe, SIZES.probe[seed] + 2 * grow), true, true),
			line(fill(`{label} summary over `, SIZES.summary + grow), false, true),
		}

		table.move(seedLines, 1, #seedLines, #lines + 1, lines)
	end

	return lines
end

-- The first line two texts differ at, with what each holds there
local function firstDifference(text: string, expected: string): string
	local got: { string } = string.split(text, "\n")
	local due: { string } = string.split(expected, "\n")

	for index: number = 1, math.max(#got, #due) do
		if got[index] ~= due[index] then
			return `line {index} read {got[index]}, where {due[index]} was due`
		end
	end

	return "no line"
end

return function (): (boolean, string | nil)
	local runName: (string, number?, boolean?, string?) -> string = runNamer()
	local happy: Mounted = mount(driving, runName, true)
	local LiveRuns: any = happy.require(happy.shared.Dev.LiveRuns)
	local config: any = happy.require(happy.server.Config.Live)
	local full: any = happy.require(happy.server.Config.Reveals).full

	-- 1) Listed just after LateReveals, which keeps its minutes and its place in the queue, out of Run all's queue, for
	-- its seeds in whole minutes, so the gates queue's line fits the panel, its name inside the run event's bytes,
	-- saved as a single run, and its module a scenario's function
	local listed: any = nil
	local plain: any = nil
	local at: number = 0
	local before: number = 0
	for index: number, run: any in LiveRuns.runs do
		if run.name == NAME then
			listed = run
			at = index
		elseif run.name == BEFORE then
			plain = run
			before = index
		end
	end

	local seedMinutes: number = #full.seeds * (full.warmup + full.window) / SECONDS_A_MINUTE
	if listed == nil or plain == nil then
		return false, `The panel doesn't list both {BEFORE} and {NAME}`
	elseif at ~= before + 1 then
		return false, `The panel lists {NAME} at {at}, not just after {BEFORE} at {before}`
	elseif table.find(LiveRuns.queue, NAME) then
		return false, `Run all's queue runs {NAME}, which only the gates' queue runs`
	elseif not table.find(LiveRuns.queue, BEFORE) then
		return false, `Run all's queue no longer runs {BEFORE}`
	elseif #NAME > NAME_BYTES then
		return false, `{NAME} is {#NAME} B, past the run event's {NAME_BYTES}`
	elseif listed.minutes ~= math.ceil(seedMinutes) then
		return false, `The panel lists {NAME} as {listed.minutes} minutes, not its {seedMinutes} rounded up`
	elseif plain.minutes ~= seedMinutes then
		return false, `The panel lists {BEFORE} as {plain.minutes} minutes, not {seedMinutes}`
	elseif not table.find(config.saved, NAME) then
		return false, `{NAME}'s report is not saved as a single run's`
	elseif type(happy.scenario) ~= "function" then
		return false, `{NAME}'s module gives a {type(happy.scenario)}, not a scenario's function`
	end

	-- 2) The booted half with every lever as the server started them and its own probe, the levers' line before it,
	-- then the calibration after the run, and the levers as they started after
	local passed: boolean, text: string? = happy.scenario()
	local one: string = drove(HALF)
	local wrong: string? = wrongHalves(happy)
	if passed ~= true or text ~= one then
		return false, `The run gave {passed}, {text}`
	elseif #happy.asked ~= 1 then
		return false, `The run asked for {#happy.asked} halves`
	elseif wrong then
		return false, `The run's half read wrong: {wrong}`
	end

	local events: { string } = {
		`Bots {BOOTED} levers: {happy.started}`,
		`half {BOOTED}`,
		`{AFTER}{CALIBRATION}`,
	}

	if table.concat(happy.events, "\n") ~= table.concat(events, "\n") then
		return false, `The run printed and asked for:\n{table.concat(happy.events, "\n")}`
	end

	-- 3) Each way it goes wrong fails the run, naming what did, the levers as they started after, and the calibration
	-- still last
	local variants: { Variant } = {
		{ kind = "booted failing", answer = failing(HALF), said = `Bots {BOOTED}: {FAILURE}` },
		{ kind = "booted throwing", answer = throwing(HALF), said = `Bots {BOOTED}: it threw: {THROW}` },
	}

	for _, variant: Variant in variants do
		local mounted: Mounted = mount(variant.answer, runName, true)
		local ok: boolean, result: string? = mounted.scenario()
		local halvesWrong: string? = wrongHalves(mounted)
		local last: string? = mounted.events[#mounted.events]
		if ok ~= false or result ~= variant.said then
			return false, `With {variant.kind}, the run gave {ok}, {result}`
		elseif #mounted.asked ~= 1 then
			return false, `With {variant.kind}, the run asked for {#mounted.asked} halves, not 1`
		elseif halvesWrong then
			return false, `With {variant.kind}, the run's half read wrong: {halvesWrong}`
		elseif last ~= `{AFTER}{CALIBRATION}` then
			return false, `With {variant.kind}, the run's last line read {last}`
		end
	end

	-- 4) A calibration after the run that stops still prints and fails nothing
	local stopping: Mounted = mount(driving, runName, false)
	local stoppedPassed: boolean, stoppedText: string? = stopping.scenario()
	local stoppedLast: string? = stopping.events[#stopping.events]
	if stoppedPassed ~= true or stoppedText ~= one then
		return false, `With the calibration after the run stopping, the run gave {stoppedPassed}, {stoppedText}`
	elseif stoppedLast ~= `{AFTER}{STOPPED}` then
		return false, `With the calibration after the run stopping, the run's last line read {stoppedLast}`
	end

	-- 5) The whole report, the half's lines where it ran them: under the size, every line the half keeps there in
	-- order and none it drops, then the verdict
	local report: any = LiveRuns.report(NAME, config.reportBytes, config.dropped)
	local kept: { string } = {}

	for _, event: string in happy.events do
		local half: string? = string.match(event, HALF_EVENT)
		if half then
			for _, each: Line in runLines(half, full.seeds) do
				LiveRuns.collect(report, each.text)
				if each.kept[half] then
					table.insert(kept, each.text)
				end
			end
		else
			LiveRuns.collect(report, event)
			table.insert(kept, event)
		end
	end

	LiveRuns.collect(report, VERDICT)
	table.insert(kept, VERDICT)

	local whole: string = LiveRuns.text(report)
	local due: string = table.concat(kept, "\n")
	local bytes: number = #due + 1 -- What the head would hold: each kept line with its newline, the last's included
	if report.full then
		return false, `{NAME}'s report came to {bytes} B, past its {config.reportBytes} B, and was cut`
	elseif whole ~= due then
		return false, `{NAME}'s report, {report.bytes} B: {firstDifference(whole, due)}`
	end

	-- 6) A plain G8 run's lines, as LateReveals, HarnessesSmoke and Run all print them, all kept as before with the
	-- reveal timing beside them
	local plainReport: any = LiveRuns.report(BEFORE, config.reportBytes, config.dropped)
	local plainKept: { string } = {}
	for _, each: Line in runLines(LOAD, full.seeds) do
		if each.kept[LOAD] then
			LiveRuns.collect(plainReport, each.text)
			table.insert(plainKept, each.text)
		end
	end

	local plainText: string = LiveRuns.text(plainReport)
	local plainDue: string = table.concat(plainKept, "\n")
	if plainReport.full or plainText ~= plainDue then
		return false, `{BEFORE}'s report, {plainReport.bytes} B: {firstDifference(plainText, plainDue)}`
	end

	-- 7) And a plain G8 run's G4 line left out too, which would put that report past what the server keeps
	local floors: any = LiveRuns.report(BEFORE, config.reportBytes, config.dropped)
	for _, each: Line in runLines(LOAD, full.seeds) do
		if string.find(each.text, " floors, upstream and stuck: ", 1, true) then
			LiveRuns.collect(floors, each.text)
		end
	end

	if LiveRuns.text(floors) ~= "" then
		return false, `{BEFORE}'s report kept its G4 lines:\n{LiveRuns.text(floors)}`
	end

	return true, nil
end
