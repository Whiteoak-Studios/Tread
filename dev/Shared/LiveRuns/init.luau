--[[
    The dev place's live runs: the scenarios its panel starts and the two
    queues its Run all and Run All + Gates take, why the server refuses one,
    a run's report and its pieces over the dev scope, and what the panel shows
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Merge = require(ReplicatedStorage.Packages.Tread.Functions.Merge)

local Reports = require(script.Reports)
local Types = require(script.Types)

local IDLE: string = "Idle" -- The panel's status before any run
local KEPT: string = "^Kept (%d+)$" -- An ask for a report the queue kept, by its place, 0 for the queue's state

-- The types callers name through the live runs, which its types file holds
export type Run = Types.Run
export type State = Types.State
export type Panel = Types.Panel
export type Report = Types.Report

local LiveRuns = {
	-- In campaign order, each about as long as its configs make it
	runs = {
		{ name = "BotsSmoke", minutes = 1.5 }, -- S0 to S7 once each, a 2 s warm-up and a 3 s window, and their builds
		{ name = "GatesSmoke", minutes = 2 }, -- The gates' seven loads the same way, S9's 2,000 sleepers and G10's 331 bodies
		{ name = "HarnessesSmoke", minutes = 2 }, -- G7's four cases at 10 s each, G8's 25 s smoke load and six openings
		{ name = "BenchS0", minutes = 7.5 }, -- 3 seeds of a 30 s warm-up and a 120 s window, as each bench run
		{ name = "BenchS1", minutes = 7.5 },
		{ name = "BenchS2", minutes = 7.5 },
		{ name = "BenchS3", minutes = 7.5 },
		{ name = "BenchS4", minutes = 7.5 },
		{ name = "BenchS3Npcs", minutes = 7.5 },
		{ name = "BenchS4Npcs", minutes = 7.5 },
		{ name = "BenchS9", minutes = 7.5 },
		{ name = "BenchS10", minutes = 7.5 },
		{ name = "BenchG10", minutes = 7.5 },
		{ name = "BenchG10Rung2", minutes = 7.5 }, -- G10's load with every NPC idle
		{ name = "ClientCost", minutes = 7.5 },
		{ name = "ParallelProbe", minutes = 0.2 }, -- The loop timed serially, then 50 batches at each of 5 worker counts
		{ name = "ParallelReturn", minutes = 0.5 }, -- P1's 600 rounds a Heartbeat apart, P4's values, P5's 28 rows of 30
		{ name = "ParallelFrames", minutes = 3 }, -- 16 arms of 300 rounds, each round a frame or two at 60 a second
		{ name = "ParallelStep", minutes = 3 }, -- At most the pool's 10 s ready wait and five 30 s waits for answers
		{ name = "ParallelBounds", minutes = 3 }, -- S3, S4 and Spread150 at 5 s and 20 s each, then the clones' waits
		{ name = "BenchS5", minutes = 7.5 },
		{ name = "BenchS6", minutes = 7.5 },
		{ name = "BenchS7", minutes = 7.5 },
		{ name = "BenchRelevancy", minutes = 8 }, -- S3 and S4 at 3 render distances, one seed of a 15 s warm-up and 60 s each
		{ name = "Openings", minutes = 1 }, -- The city block's markers 20 at a time, 3 s a batch
		{ name = "GapCrossing", minutes = 2 }, -- Four passes of three sprints across the 2-stud gap, the player still
		{ name = "LateReveals", minutes = 31.5 }, -- 3 seeds of a 30 s warm-up and a 600 s window

		-- G8's load as booted, in process, 3 seeds of a 30 s warm-up and a 600 s window, and two calibrations, in
		-- whole minutes so the gates queue's line fits the panel
		{ name = "LateRevealsHalves", minutes = 32 },

		{ name = "Corrections", minutes = 0.1 }, -- Prints the counts kept since each player joined
		{ name = "HitAgreement", minutes = 8.4 }, -- A 3 s settle, then 4 cases of a 3 s warm-up, 120 s firing, 2 s drain
		{ name = "Versus", minutes = 4 }, -- S3, S4 and both at 300 players, a 10 s warm-up and a 40 s window each
		{ name = "GoA0", minutes = 0.5 }, -- Every real player sent to a fresh A0 server, whose quick program then runs there
		{ name = "RelayWorkers", minutes = 1.5 }, -- Two relay copies matched, the pool, S4 and S3 on it, 10 s and 20 s each
		{ name = "BenchWorkers", minutes = 11 }, -- S3 and S4 serial then on the workers, a 30 s warm-up and 120 s each
		{ name = "BenchSpread", minutes = 12 }, -- 149 and 299 bots a cell each, serial then on the workers, 30 s and 120 s
		{ name = "BenchStep", minutes = 7 }, -- S4, Spread150 and Spread300 with the levers off then on, 10 s and 50 s each
		{ name = "BenchStepNoise", minutes = 7 }, -- The same loads with no lever flipped in either half
		{ name = "BenchStepMemory", minutes = 2.5 }, -- Rooms150 among walls with verdict memory off then on, 10 s and 50 s
		{ name = "BenchStepSplit", minutes = 7 }, -- The step loads with the split by stage off and on, 10 s and 50 s each
		{ name = "BenchStepNpcs", minutes = 2.5 }, -- S4Npcs with the NPCs' budget off then on, 10 s and 50 s
		{ name = "BenchStepLevers", minutes = 5 }, -- Session 2's levers each alone, S4 and Spread300, 10 s and 50 s
		{ name = "ClientParallel", minutes = 3 }, -- P6 then P8 on every real client, each beside G5, 10 s and 60 s

		-- 10,000 walks of 20 steps of the real step over the island copy, a calibration before and after
		{ name = "G1Walks", minutes = 2 },
	} :: { Run },

	-- What Run all runs one after another on one server, each a listed run needing neither a player's hands nor a server
	-- booted another way, the probe's Actors last so they run nothing before it
	queue = {
		"BenchS0",
		"BenchS1",
		"BenchS2",
		"BenchS3",
		"BenchS4",
		"BenchS5",
		"BenchS6",
		"BenchS7",
		"BenchS3Npcs",
		"BenchS4Npcs",
		"BenchS9",
		"BenchS10",
		"BenchRelevancy",
		"BenchG10",
		"BenchG10Rung2",
		"LateReveals",
		"Openings",
		"ClientCost",
		"RelayWorkers",
		"BenchWorkers",
		"ParallelProbe",
	},

	-- What Run All + Gates runs one after another on one server, the live runs the gates are read from: G1's walks
	-- first, so the step is timed before any bot load has run on the server, then the smokes, the late reveals' half,
	-- G3's two loads once before Run all's queue, that queue but its probe, ClientCost once more as G5's own, and the
	-- probe's Actors last so they run nothing before it. Corrections needs a player's play, HitAgreement a delay tool
	-- set on the player's device for each of its pings and GoA0 sends every player to another server, so none is here,
	-- and the spikes are other places
	gates = {
		"G1Walks",
		"BotsSmoke",
		"GatesSmoke",
		"HarnessesSmoke",
		"LateRevealsHalves",
		"BenchS3Npcs",
		"BenchS4Npcs",
		"BenchS0",
		"BenchS1",
		"BenchS2",
		"BenchS3",
		"BenchS4",
		"BenchS5",
		"BenchS6",
		"BenchS7",
		"BenchS3Npcs",
		"BenchS4Npcs",
		"BenchS9",
		"BenchS10",
		"BenchRelevancy",
		"BenchG10",
		"BenchG10Rung2",
		"LateReveals",
		"Openings",
		"ClientCost",
		"RelayWorkers",
		"BenchWorkers",
		"ClientCost",
		"ParallelProbe",
	},

	ALL = "Run all", -- The ask that starts Run all's queue and the queue's title, which no run is named
	GATES = "Run All + Gates", -- The ask that starts the gates' queue and the queue's title, which no run is named
}

-- The listed run of that name, nil for one not listed
local function find(name: string): Run?
	for _, run: Run in LiveRuns.runs do
		if run.name == name then
			return run
		end
	end

	return nil
end

-- The names a queue's ask runs in their order, Run all's or Run All + Gates', nil for an ask that starts no queue
function LiveRuns.queued(ask: string): { string }?
	if ask == LiveRuns.ALL then
		return LiveRuns.queue
	elseif ask == LiveRuns.GATES then
		return LiveRuns.gates
	end

	return nil
end

--[[
    Why the server refuses a player's ask to start a run, nil when it
    doesn't: any ask while another run is going first, a queue's among
    them, then a name the list doesn't have, the queues' asks aside
--]]

function LiveRuns.refusal(running: string?, name: string): string?
	if running then
		return `{running} is still running`
	elseif not LiveRuns.queued(name) and not find(name) then
		return `no live run is named {name}`
	end

	return nil
end

-- The ask for the report the queue kept at that place, from 1, or with 0 for the queue's state and its list
function LiveRuns.kept(index: number): string
	return `Kept {index}`
end

-- The place an ask for a kept report names, nil for an ask that is none
function LiveRuns.keptIndex(name: string): number?
	local index: string? = string.match(name, KEPT)
	if index then
		return tonumber(index)
	end

	return nil
end

--[[
    A queue's status line under its title: the run going, about how long
    it runs, how many of the queue's names follow it and about how many
    whole minutes they take, or once it is done, how many it kept and failed
--]]

function LiveRuns.queueStatus(
	title: string,
	names: { string },
	going: string?,
	left: number,
	kept: number,
	failed: number
): string
	local tally: string = `{kept} kept, {failed} failed`
	if not going then
		return `{title} done: {tally}`
	end

	local run: Run? = find(going)
	local length: string = ""
	if run then
		length = `, about {run.minutes} min`
	end

	-- The runs left are the queue's last ones, since a name it holds twice is run twice
	local minutes: number = 0
	for index: number = #names - left + 1, #names do
		local after: Run? = find(names[index])
		if after then
			minutes += after.minutes
		end
	end

	return `{title}: {going} running{length}, {left} left after it, about {math.round(minutes)} min, {tally}`
end

-- The panel before any run
function LiveRuns.idle(): Panel
	return { status = IDLE, queue = "", text = "" }
end

--[[
    What the panel shows once the server says a run's state. Running and a
    kept Report clear the report and Piece adds to it, while Passed, Failed
    and Refused set only the status, so a refused click never wipes a report
    not yet copied, and Queue sets the queue's line alone. The kept list is
    the panel's buttons, so it leaves what shows as it was
--]]

function LiveRuns.apply(panel: Panel, state: State, text: string): Panel
	local queue: string = panel.queue

	if state == "Running" then
		local run: Run? = find(text)
		local status: string = `Running {text}`
		if run then
			status = `Running {text}, about {run.minutes} min`
		end

		return { status = status, queue = queue, text = "" }
	elseif state == "Piece" then
		return { status = panel.status, queue = queue, text = `{panel.text}{text}` }
	elseif state == "Passed" then
		return { status = `Done: {text} passed`, queue = queue, text = panel.text }
	elseif state == "Failed" then
		return { status = `Failed: {text}`, queue = queue, text = panel.text }
	elseif state == "Queue" then
		return { status = panel.status, queue = text, text = panel.text }
	elseif state == "Report" then
		return { status = `Report {text}`, queue = queue, text = "" }
	elseif state == "Kept" then
		return { status = panel.status, queue = queue, text = panel.text }
	end

	return { status = `Refused: {text}`, queue = queue, text = panel.text }
end

-- Every member a part lists is defined with its signature, and every member a file defines is listed
local _: Types.Own, _: Types.Reports = LiveRuns, Reports
local _: typeof(LiveRuns), _: typeof(Reports) = LiveRuns :: Types.Own, Reports :: Types.Reports

-- Each sibling's functions join the module's table, and a name defined twice stops the load
Merge(LiveRuns, { Reports }, "LiveRuns")

return LiveRuns :: Types.LiveRuns
