--[[
    A seed's measurements that stay on the server. The panel keeps its
    own lines and size limit. The full series never travels on Volt
--]]

--!strict
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Compare = require(ServerScriptService.Server.Bots.Compare)
local Config = require(ServerScriptService.Server.Bots.Config)
local Lists = require(script.Parent.Lists)
local Types = require(ServerScriptService.Server.Bots.Config.Types.Run)
local Viewers = require(script.Parent.Viewers)

local FOLDER: string = "BenchmarkWindows"
local COUNTS: { string } = {
	"ticks",
	"dropped",
	"relayOpportunities",
	"relayStarts",
	"relayCompleted",
	"relayDropped",
	"relayMeasured",
	"measuredRecordsSent",
	"measuredRecordsCut",
	"measuredCrowdRest",
	"measuredBytesOut",
	"relaySkipped",
	"recordsSent",
	"recordsCut",
	"bytesOut",
	"antiEspTests",
	"antiEspHidden",
	"antiEspFailOpens",
	"antiEspTerrainCalls",
	"antiEspTerrainHits",
	"antiEspTerrainFailures",
	"antiEspRays",
}

type Counts = { [string]: number }

local Report = {}

-- Keep interval counters in the server report. Eight loads share one smoke panel, so only repeat
-- the key counts there. Each full benchmark keeps its existing summary fields.
function Report.panel(name: string, smoke: boolean): boolean
	if smoke then
		return name == "ticks" or name == "dropped" or name == "relayDropped" or name == "viewerBytes"
	end

	return name ~= "realPlayers"
		and string.sub(name, 1, 14) ~= "antiEspTerrain"
		and name ~= "relayOpportunities"
		and name ~= "relayStarts"
		and name ~= "relayCompleted"
		and name ~= "relayMeasured"
		and string.sub(name, 1, 8) ~= "measured"
end

-- Copy the totals and the interval order before the panel sorts the same samples into percentiles
function Report.series(samples: Types.Samples): (Counts, Types.Samples)
	local totals: Counts = {}
	local readings: Types.Samples = {}
	for _, name: string in COUNTS do
		local list: { number }? = samples[name]
		if list then
			totals[name] = Lists.sum(list)
			readings[name] = table.clone(list)
		end
	end

	for _, name: string in { "seconds", "realPlayers", "viewerBytes", "antiEspMs", "antiEspP95Ms" } do
		local list: { number }? = samples[name]
		if list then
			readings[name] = table.clone(list)
		end
	end

	return totals, readings
end

-- The parts of the running settings that a comparison needs beside its figures
function Report.settings(
	shared: Tread.Shared,
	settings: Tread.ServerSettings,
	timing: Config.Timing,
	bots: number,
	mode: string
): { [string]: any }
	local relay = settings.relay
	return {
		mode = mode,
		terrain = settings.antiEsp ~= nil and settings.antiEsp.terrainBlocked ~= nil,
		simulation = shared.rates.simulation,
		relay = shared.rates.relay,
		outOfView = settings.tiers.outOfView ~= nil,
		changes = relay ~= nil and relay.changes == true,
		bots = bots,
		warmup = timing.warmup,
		window = timing.window,
		interval = timing.interval,
	}
end

-- Publish only a complete JSON document, and never replace a previous run of the same seed
function Report.save(
	label: string,
	settings: { [string]: any },
	taken: Types.Taken,
	figures: Compare.Figures,
	viewers: Viewers.Window,
	diagnostics: Counts?
)
	local totals: Counts, reads: Types.Samples = Report.series(taken.samples)
	local json: string = HttpService:JSONEncode({
		label = label,
		settings = settings,
		elapsed = taken.elapsed,
		complete = taken.readout.lost == 0 and #taken.readout.times > 0,
		figures = figures,
		totals = totals,
		reads = reads,
		launched = { viewers = viewers.reads, series = viewers.series, resets = viewers.resets },
		diagnostics = diagnostics,
	})

	local folder: Instance? = ServerStorage:FindFirstChild(FOLDER)
	if not folder then
		local windows: Folder = Instance.new("Folder")
		windows.Name = FOLDER
		windows.Parent = ServerStorage
		folder = windows
	end

	local parent: Instance = folder :: Instance
	local value: StringValue = Instance.new("StringValue")
	value.Name = `{#parent:GetChildren() + 1} {label}`
	value.Value = json
	value.Parent = parent
end

return Report
