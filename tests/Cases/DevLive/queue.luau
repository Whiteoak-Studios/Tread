--[[
    Each queue holds its runs in their order, each a listed run, Run All +
    Gates' Run all's whole and the probe last, each ask names its queue, and
    the server keeps a failed run's report and a thrown one's and goes on
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local LIVE: string = "dev/Server/Live.luau"
local FAILING: string = "BenchS3" -- The stand-in run that returns false
local THROWING: string = "BenchS9" -- The one that throws
local GATES: string = "Run All + Gates" -- The gates queue's ask and its button's text, exactly
local LAST: string = "ParallelProbe" -- Its Actors run nothing before it in either queue
-- Runs the gates queue leaves out, needing a player's play, a delay tool on the player's device or another server
local OUT: { string } = { "Corrections", "HitAgreement", "GoA0" }
local RUN: string = "BenchS0" -- A run's name, which starts no queue

local ORDER: { string } = {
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
}

-- G1's walks, the smokes, the late reveals' half, G3's loads once, Run all's queue but its probe, G5's ClientCost, then
-- the probe
local GATES_ORDER: { string } = {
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
}

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local shared: any = dataModel:GetService("ReplicatedStorage").Shared
	local LiveRuns: any = loaded.require(shared.Dev.LiveRuns)

	-- 1) Each queue's order, each a run the panel lists
	if table.concat(LiveRuns.queue, ",") ~= table.concat(ORDER, ",") then
		return false, `The queue runs {table.concat(LiveRuns.queue, ",")}`
	elseif LiveRuns.GATES ~= GATES then
		return false, `The gates queue's ask is {LiveRuns.GATES}, not {GATES}`
	elseif table.concat(LiveRuns.gates, ",") ~= table.concat(GATES_ORDER, ",") then
		return false, `The gates queue runs {table.concat(LiveRuns.gates, ",")}`
	end

	local listed: { [string]: boolean } = {}
	for _, run: any in LiveRuns.runs do
		listed[run.name] = true
	end

	for _, names: { string } in { LiveRuns.queue, LiveRuns.gates } do
		for _, name: string in names do
			if not listed[name] then
				return false, `A queue runs {name}, which the panel doesn't list`
			end
		end
	end

	-- 2) The gates queue holds Run all's, each name in Run all's order, its probe last and none of the runs left out
	local matched: number = 0 -- Run all's names found so far in the gates queue, in Run all's order
	for _, name: string in LiveRuns.gates do
		if name == LiveRuns.queue[matched + 1] then
			matched += 1
		end
	end

	if matched < #LiveRuns.queue then
		local missing: string = LiveRuns.queue[matched + 1]
		return false, `The gates queue leaves out Run all's {missing}, or runs it out of Run all's order`
	elseif LiveRuns.gates[#LiveRuns.gates] ~= LAST then
		return false, `The gates queue ends with {LiveRuns.gates[#LiveRuns.gates]}, not {LAST}`
	end

	for _, name: string in OUT do
		if table.find(LiveRuns.gates, name) then
			return false, `The gates queue runs {name}`
		end
	end

	-- 3) Each queue's ask names its own queue, and a run's name none
	if LiveRuns.queued(LiveRuns.ALL) ~= LiveRuns.queue or LiveRuns.queued(GATES) ~= LiveRuns.gates then
		return false, "A queue's ask names the other queue's runs, or none"
	elseif LiveRuns.queued(RUN) ~= nil then
		return false, `The ask {RUN} names a queue`
	end

	-- 4) The server's queue over a stand-in runner, its dev scope, bot panel and Runner standing in too
	local results: { [any]: any } = {
		[shared.Network.Server] = {},
		[server.BotPanel] = {},
		[server.Runner] = {},
	}

	local Live: any = Kit.loader(dataModel, { [server.Live] = LIVE }, results, loaded.require)(server.Live)
	local ran: { string } = {}
	local kept: { string } = {}

	Live.drain(LiveRuns.ALL, LiveRuns.queue, function (name: string, left: number): (boolean, string)
		table.insert(ran, `{name} {left}`)
		if name == THROWING then
			error("a stand-in throw", 0)
		end

		return name ~= FAILING, `{name}'s report`
	end, function (name: string, passed: boolean, text: string)
		table.insert(kept, `{name} {passed} {text}`)
	end)

	for index: number, name: string in ORDER do
		local left: number = #ORDER - index
		local passed: boolean = name ~= FAILING and name ~= THROWING
		local text: string = `{name}'s report`
		if name == THROWING then
			text = `{name}: its run threw: a stand-in throw`
		end

		if ran[index] ~= `{name} {left}` then
			return false, `Run {index} of the queue was {ran[index]}, not {name} with {left} left`
		elseif kept[index] ~= `{name} {passed} {text}` then
			return false, `Report {index} of the queue was kept as {kept[index]}`
		end
	end

	if #ran ~= #ORDER or #kept ~= #ORDER then
		return false, `The queue ran {#ran} and kept {#kept} of its {#ORDER}`
	end

	return true, nil
end
