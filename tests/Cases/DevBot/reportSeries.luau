--[[
    A report carries interval totals, flags and ordered real viewer
    readings separately from the panel's percentiles and application work
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")
local Window = require("../../Fixtures/DevStep/Window")

return function (): (boolean, string?)
	local loaded: Harness.Loaded = Harness.load()
	local run: any = loaded.game:GetService("ServerScriptService").Server.Bots.Run
	local Report: any = loaded.require(run.Report)
	local Run: any = Window.run()
	local taken: any = Window.taken()
	taken.samples.viewerBytes = { 3000, 1000 }
	taken.samples.relayOpportunities = { 20, 10 }
	taken.samples.relayStarts = { 18, 9 }
	taken.samples.measuredRecordsSent = { 80, 15 }
	local figures: any = Run.figures(taken)
	local totals: any, reads: any = Report.series(taken.samples)
	Run.lines("Bots S3 seed 1", taken)
	table.sort(taken.samples.viewerBytes)
	if figures.viewerP95 ~= 3000 or reads.viewerBytes[1] ~= 3000 or reads.viewerBytes[2] ~= 1000 then
		return false, "Sorting the panel also sorted the real viewer samples in the report"
	elseif
		totals.viewerBytes
		or totals.relayOpportunities ~= 30
		or totals.relayStarts ~= 27
		or totals.measuredRecordsSent ~= 95
	then
		return false, "The interval sums confused scheduled, started or sent work with rolling traffic"
	end

	-- The sidecar owns the new interval counters. Keep the old benchmark summary, and limit the two
	-- smoke suites to a short summary so all their seed results fit on the panel.
	if
		Report.panel("measuredRecordsSent", false)
		or Report.panel("relayStarts", false)
		or Report.panel("realPlayers", false)
	then
		return false, "A new sidecar counter was repeated in the panel summary"
	elseif not Report.panel("relayDropped", false) or not Report.panel("antiEspTests", false) then
		return false, "A previous benchmark summary field was lost"
	elseif Report.panel("antiEspTests", true) or not Report.panel("viewerBytes", true) then
		return false, "The smoke summary did not keep its short list"
	end

	local settings: any = Report.settings(
		{ rates = { simulation = 30, relay = 20 } },
		{ tiers = { outOfView = {} }, relay = { changes = true } },
		{ warmup = 30, window = 120, interval = 1 },
		149,
		"workers"
	)

	if not settings.outOfView or not settings.changes or settings.simulation ~= 30 or settings.relay ~= 20 then
		return false, "The report missed a lever or a configured rate"
	end

	return true, nil
end
