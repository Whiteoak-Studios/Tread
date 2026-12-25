--[[
    A second at 30 simulation ticks and 20 relay ticks, followed by two
    ticks of catch-up at two different places in the relay's phase
--]]

--!strict
local Rig = require("../../Fixtures/Server/Rig")

local SIMULATION: number = 30
local RELAY: number = 20
local CATCH_UP: number = 2

return function (): (boolean, string | nil)
	local rig: Rig.Rig = Rig.new(function (shared: any)
		shared.rates.simulation = SIMULATION
		shared.rates.relay = RELAY
	end)

	local server: any = rig:start()
	local Stages: any = rig:require(rig.tread.Server.Stages)
	local stop: () -> () = Stages.watchRates()
	local initial: any = Stages.counts()
	if initial.steps ~= 0 or initial.starts ~= 0 or initial.completed ~= 0 or initial.opportunities ~= 0 then
		return false, "The server counted work before its first Heartbeat"
	end

	local runs: { number } = {}
	local Characters: any = rig:require(rig.tread.Server.Characters)
	local relay: any = Characters.relay
	Characters.relay = function (relayTick: number, tick: number)
		table.insert(runs, tick)
		relay(relayTick, tick)
	end

	rig:tick(SIMULATION)
	local read: any = Stages.counts()
	if read.steps ~= SIMULATION or read.opportunities ~= RELAY or read.starts ~= RELAY then
		return false, `The second gave {read.steps} ticks, {read.opportunities} due and {read.starts} starts`
	elseif read.completed ~= RELAY or read.measured ~= RELAY or read.dropped ~= 0 or #runs ~= RELAY then
		return false,
			`Of {#runs} dispatches, {read.completed} ended, {read.dropped} dropped and {read.measured} counted`
	elseif table.concat(runs, ",", 1, 4) ~= "2,3,5,6" then
		return false, `The relay ran on ticks {table.concat(runs, ",")}`
	end

	-- Ticks 31 and 32 only owe one relay run. Ticks 33 and 34 owe one too, on 33, not the last tick
	rig.frames:run(CATCH_UP / rig.rate)
	rig.frames:run(CATCH_UP / rig.rate)
	local after: any = Stages.counts()
	if after.steps ~= 34 or after.starts ~= 22 or after.opportunities ~= 22 or runs[21] ~= 32 or runs[22] ~= 33 then
		return false, `Two catch-ups got to tick {after.steps} with the relay on {table.concat(runs, ",")}`
	end

	-- Ticks 35 and 36 each owe a run but only the last runs. The snapshots left the stats deltas alone
	rig.frames:run(CATCH_UP / rig.rate)
	local last: any = Stages.counts()
	local stats: any = server:stats()
	if last.steps ~= 36 or last.opportunities ~= 24 or last.starts ~= 23 or last.measured ~= 23 or runs[23] ~= 36 then
		return false, `The last catch-up took {last.steps} ticks to {last.starts} starts of {last.opportunities} due`
	elseif stats.ticks ~= 36 or stats.relaySkipped ~= 1 or #rig:reported("stage") ~= 0 then
		return false, `Stats gave {stats.ticks} ticks, {stats.relaySkipped} skipped and {#rig:reported("stage")} errors`
	end

	stop()
	rig:tick(1)
	if Stages.counts().measured ~= 0 then
		return false, "A stopped window still measured relay work"
	end

	return true, nil
end
