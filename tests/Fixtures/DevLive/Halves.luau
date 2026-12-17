--[[
    LateRevealsHalves mounted over the real levers with a stand-in dev game,
    Reveals, calibration and bot run, the answers that run gives, and why
    the half it was asked for reads wrong
--]]

--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local task = require("@lune/task")

local Harness = require("../DevServer/Harness")
local Kit = require("../Exploits/Kit")

local NAME: string = "LateRevealsHalves"
local BEFORE: string = "LateReveals" -- The run listed just above it, which stays in Run all's queue
local SCENARIO: string = "dev/Server/Scenarios/LateRevealsHalves.luau"
local LEVERS: string = "dev/Server/Bots/Levers.luau"
local RUN: string = "dev/Server/Bots/Run.luau"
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

-- What the stand-in calibration times, a live server's line, one clause a constant
local LOOP: string = "native loop µs a pass of 1024 B p50/p95 10.879/12.672"
local BLOCKCAST: string = "Blockcast µs a cast p50/p95 1.481/1.609"
local SAMPLES: string = "400 samples each over 0.766 s at 130.59 Heartbeats a second"
local CALIBRATION: string = `{LOOP}; {BLOCKCAST}; {SAMPLES}`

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
export type Answer = (half: string?) -> (boolean, string)

export type Mounted = {
	scenario: any,
	Levers: any,
	started: string, -- The levers' line as the stand-in server booted them, before the run
	asked: { Asked },
	events: { string }, -- Each line the scenario printed and each half asked for, as half <name>, in order
	require: (target: any) -> any,
	server: any,
	shared: any,
}

local Halves = {}

Halves.NAME = NAME
Halves.BEFORE = BEFORE
Halves.LOAD = LOAD
Halves.HALF = HALF
Halves.BOOTED = BOOTED
Halves.FAILURE = FAILURE
Halves.THROW = THROW
Halves.STOPPED = STOPPED
Halves.AFTER = AFTER
Halves.CALIBRATION = CALIBRATION

--[[
    The far rate under load as runs/scale, nil while off
--]]

local function underLoadOf(Relay: any): string?
	local underLoad: any = Relay.underLoad()
	if underLoad == nil then
		return nil
	end

	return `{underLoad.runs}/{underLoad.scale}`
end

--[[
    A half's line from a stand-in run that drove and cleaned up
--]]

local function drove(half: string?): string
	return `Bots {LOAD}/{half}: drove and cleaned up`
end

Halves.drove = drove

--[[
    A stand-in run's answer that drives and cleans up every half
--]]

local function driving(half: string?): (boolean, string)
	return true, drove(half)
end

Halves.driving = driving

--[[
    A stand-in run that fails the half named and drives the others
--]]

function Halves.failing(failed: string): Answer
	return function (half: string?): (boolean, string)
		if half == failed then
			return false, `Bots {LOAD}/{half}: {FAILURE}`
		end

		return driving(half)
	end
end

--[[
    A stand-in run that throws in the half named and drives the others
--]]

function Halves.throwing(thrown: string): Answer
	return function (half: string?): (boolean, string)
		if half == thrown then
			error(THROW, 0)
		end

		return driving(half)
	end
end

--[[
    The real Run's name for a run, from a game of its own whose dev game
    and fleet stand in, since requiring them starts the dev game's server
--]]

local function runNamer(): (name: string, distance: number?, workers: boolean?, half: string?) -> string
	local loaded: Harness.Loaded = Harness.load()
	local server: any = loaded.game:GetService("ServerScriptService").Server
	local results: { [any]: any } = { [server.Game] = {}, [server.Bots.Fleet] = {} }

	return Kit.loader(loaded.game, { [server.Bots.Run] = RUN }, results, loaded.require)(server.Bots.Run).runName
end

Halves.runNamer = runNamer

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

	--[[
	    Keeps a call the stand-in run was asked for, with the relay's budget
	    and far rate as they stand, and its half's name among the events
	--]]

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

Halves.mount = mount

--[[
    The run mounted to drive and clean up with a calibration that times the
    server, and the live runs, their numbers and G8's full timing as its
    game requires them
--]]

function Halves.happy(): (Mounted, any, any, any)
	local runName: (string, number?, boolean?, string?) -> string = runNamer()
	local happy: Mounted = mount(driving, runName, true)
	local LiveRuns: any = happy.require(happy.shared.Dev.LiveRuns)
	local config: any = happy.require(happy.server.Config.Live)
	local full: any = happy.require(happy.server.Config.Reveals).full

	return happy, LiveRuns, config, full
end

--[[
    Why the half a run asked for reads wrong, nil when it reads right: one
    call, through runWorkers of G8 in process, with a probe of its own
    named by its half, kept its always-sent samples and made with every
    lever as the server booted them, the frame caps on as booted, and the
    levers as they started once the run is over
--]]

function Halves.wrongHalves(mounted: Mounted): string?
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

return Halves
