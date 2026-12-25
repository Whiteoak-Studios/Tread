--[[
    A bot run's mode line names the relay workers the server started, the
    load's views on them or not, one asking on a server with none running
    serial, the views in process and on each, and the split and the clocks
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local RUN: string = "dev/Server/Bots/Run.luau"

-- The workers clause each line opens with, past its label
local ASKED: string = "Bots S3 seed 1 mode: no relay workers started, so this load, which asked for them, runs serial"
local ON_WORKERS: string = "Bots S4/workers seed 1 mode: 4 relay workers started, on for this load"
local OFF_WORKERS: string = "Bots S4/serial seed 1 mode: 4 relay workers started, off for this load"
local TWO_WORKERS: string = "Bots S4 seed 1 mode: 2 relay workers started, off for this load"

-- Each case: the label, the workers started, what the load asked for, the views in process and on each worker, and
-- whether the split and the relay's clocks are on
type Case = {
	label: string,
	started: number,
	asked: boolean?,
	inProcess: number,
	views: { number },
	split: boolean,
	clocks: boolean,
	line: string,
}

local CASES: { Case } = {
	{
		label = "Bots S3 seed 1",
		started = 0,
		asked = nil,
		inProcess = 1,
		views = {},
		split = false,
		clocks = false,
		line = "Bots S3 seed 1 mode: no relay workers started; views 1 in process; split off, relay clocks off",
	},
	{
		label = "Bots S3 seed 1",
		started = 0,
		asked = true,
		inProcess = 150,
		views = {},
		split = false,
		clocks = true,
		line = `{ASKED}; views 150 in process; split off, relay clocks on`,
	},
	{
		label = "Bots S4/workers seed 1",
		started = 4,
		asked = true,
		inProcess = 1,
		views = { 37, 38, 37, 37 },
		split = true,
		clocks = false,
		line = `{ON_WORKERS}; views 1 in process, 37/38/37/37 on the workers; split on, relay clocks off`,
	},
	{
		label = "Bots S4/serial seed 1",
		started = 4,
		asked = false,
		inProcess = 150,
		views = { 0, 0, 0, 0 },
		split = true,
		clocks = true,
		line = `{OFF_WORKERS}; views 150 in process, 0/0/0/0 on the workers; split on, relay clocks on`,
	},
	{
		label = "Bots S4 seed 1",
		started = 2,
		asked = nil,
		inProcess = 150,
		views = { 0, 0 },
		split = false,
		clocks = false,
		line = `{TWO_WORKERS}; views 150 in process, 0/0 on the workers; split off, relay clocks off`,
	},
}

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server

	-- Stand-ins for the dev game and its fleet, whose real modules start the dev game's server when required
	local results: { [any]: any } = { [server.Game] = {}, [server.Bots.Fleet] = {} }
	local Run: any = Kit.loader(dataModel, { [server.Bots.Run] = RUN }, results, loaded.require)(server.Bots.Run)

	for _, case: Case in CASES do
		local line: string =
			Run.modeLine(case.label, case.started, case.asked, case.inProcess, case.views, case.split, case.clocks)
		if line ~= case.line then
			return false, `{case.label}'s mode line read:\n{line}\nnot:\n{case.line}`
		end
	end

	return true, nil
end
