--[[
    A timed-out worker round counts as a start and a drop with only
    its queued work measured, and the next round completes once
--]]

--!strict
local Lockstep = require("../../Fixtures/Server/Lockstep")

local WORKERS: number = 2
local TIMEOUT: number = 1 -- Seconds on the server's stand-in clock
local QUARTER: number = 0.25 -- One quarter of a tick

return function (): (boolean, string | nil)
	local side: Lockstep.Side = Lockstep.side({ workers = WORKERS, timeout = TIMEOUT })
	local Stages: any = side.rig:require(side.rig.tread.Server.Stages)
	local now: number = 1000
	local scope: any = getfenv(side.rig.Server.start)
	scope.os = {
		clock = function (): number
			return now
		end,
	}

	side.server:stats()
	local stop: () -> () = Stages.watchRates()
	Lockstep.beat(side, 1)
	Lockstep.beat(side, QUARTER)
	local held: any = Stages.counts()
	if held.steps ~= 1 or held.starts ~= 1 or held.completed ~= 0 or held.dropped ~= 0 or held.measured ~= 0 then
		return false, "Polling a held round counted an end or a second start"
	end

	now += TIMEOUT
	Lockstep.beat(side, QUARTER)
	local given: any = Stages.counts()
	local stats: any = side.server:stats()
	if given.completed ~= 0 or given.dropped ~= 1 or given.measured ~= 1 or given.starts ~= 1 then
		return false, "A timeout counted as a completion or lost its dispatch"
	elseif given.bytesOut ~= stats.bytesOut or given.recordsSent ~= stats.recordsSent or stats.relayDropped ~= 1 then
		return false, "A dropped run counted work that did not make it through"
	end

	Lockstep.beat(side, 1)
	side.pool:deliver()
	Lockstep.beat(side, QUARTER)
	local nextRun: any = Stages.counts()
	stop()
	if nextRun.starts ~= 2 or nextRun.completed ~= 1 or nextRun.dropped ~= 1 or nextRun.measured ~= 2 then
		return false, "The round following a timeout did not complete exactly once"
	end

	return true, nil
end
