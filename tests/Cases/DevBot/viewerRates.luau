--[[
    Launched bytes per viewer use each clock gap, keep the first interval
    and restart for a new instance, a reset of either counter or a new clock
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")

return function (): (boolean, string?)
	local loaded: Harness.Loaded = Harness.load()
	local run: any = loaded.game:GetService("ServerScriptService").Server.Bots.Run
	local Viewers: any = loaded.require(run.Viewers)
	local window: any = Viewers.new()
	local first: any, arrival: any = {}, {}
	local counters: any = { bytesOut = 400, packetsOut = 3 }
	Viewers.take(window, first, 1, 0, counters)
	counters.bytesOut, counters.packetsOut = 600, 5
	Viewers.take(window, first, 1.5, 1, counters)
	Viewers.take(window, arrival, 1.5, 1, counters)
	local initial: any = window.reads[1]
	if #window.reads ~= 1 or initial.bytesPerSecond ~= 400 or initial.packets ~= 2 or initial.seconds ~= 0.5 then
		return false, "The opening interval was lost or a new viewer inherited earlier bytes"
	end

	Viewers.take(window, first, 2, 2, { bytesOut = 4, packetsOut = 6 })
	Viewers.take(window, arrival, 2, 2, { bytesOut = 800, packetsOut = 1 })
	Viewers.take(window, first, 2, 3, { bytesOut = 6, packetsOut = 7 })
	Viewers.take(window, first, 4, 4, { bytesOut = 14, packetsOut = 8 })
	Viewers.take(window, arrival, 4, 4, { bytesOut = 800, packetsOut = 1 })
	Viewers.take(window, first, 1, 5, { bytesOut = 50, packetsOut = 10 })
	if #window.reads ~= 3 or window.series ~= 5 or window.resets ~= 3 then
		return false, "A reset or zero interval made a spurious measurement"
	elseif window.reads[2].bytesPerSecond ~= 5 or window.reads[2].packets ~= 2 or window.reads[3].bytes ~= 0 then
		return false, "The new series lost bytes or mixed viewers"
	end

	return true, nil
end
