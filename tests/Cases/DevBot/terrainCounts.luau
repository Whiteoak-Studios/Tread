--[[
    The server report keeps actual heightfield calls and native casts
    apart even when no ray reaches the engine. Keep those totals out of
    the limited panel and retain the stage time series
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")

return function (): (boolean, string?)
	local loaded: Harness.Loaded = Harness.load()
	local run: any = loaded.game:GetService("ServerScriptService").Server.Bots.Run
	local Report: any = loaded.require(run.Report)
	local samples: any = {
		antiEspTerrainCalls = { 6, 2 },
		antiEspTerrainHits = { 6, 0 },
		antiEspTerrainFailures = { 0, 1 },
		antiEspRays = { 0, 1 },
		antiEspMs = { 1, 0.5 },
		antiEspP95Ms = { 1, 1 },
	}
	local totals: any, reads: any = Report.series(samples)
	assert(totals.antiEspTerrainCalls == 8 and totals.antiEspTerrainHits == 6)
	assert(totals.antiEspTerrainFailures == 1 and totals.antiEspRays == 1)
	assert(reads.antiEspMs[2] == 0.5 and reads.antiEspP95Ms[2] == 1)
	assert(not Report.panel("antiEspTerrainHits", false) and Report.panel("antiEspRays", false))

	return true, nil
end
