--[[
    The running server's block submissions with diagnostics on and off.
    Starting inside a round counts its sends once, leaves its placements
    outside the window and keeps every stats delta available
--]]

--!strict
local Lockstep = require("../../Fixtures/Server/Lockstep")

local WORKERS: number = 2
local TIMEOUT: number = 60 -- Seconds, beyond every round in the trace
local TICKS: number = 5

type Side = Lockstep.Side

-- The same stage clock and held rounds with and without observation
local function run(enabled: boolean): (Side, any, any)
	local side: Side = Lockstep.side({ workers = WORKERS, timeout = TIMEOUT })
	local Diagnostics: any = side.rig:require(side.rig.tread.Server.Diagnostics)
	local Store: any = side.rig:require(side.rig.tread.Server.Store)
	local now: number = 0
	Store.clock = function (): number
		return now
	end

	for tick: number = 1, TICKS do
		now = tick / side.rig.rate
		Lockstep.beat(side, 1)
		if enabled and tick == 1 then
			Diagnostics.start()
		end

		side.pool:deliver()
		Lockstep.beat(side, 0)
		Diagnostics.sample()
	end

	return side, Diagnostics.finish(), side.server:stats()
end

return function (): (boolean, string | nil)
	local off: Side, empty: any, before: any = run(false)
	local on: Side, read: any, after: any = run(true)

	if next(empty) ~= nil or read.samples ~= TICKS or after.ticks ~= TICKS then
		return false, "The diagnostic window missed a sample or consumed the server's stats"
	elseif #on.rig:reported("stage") > 0 or #off.rig:reported("stage") > 0 then
		return false, "A stage failed in one of the two runs"
	elseif before.bytesOut ~= after.bytesOut or before.antiEspTests ~= after.antiEspTests then
		return false, "Observation changed the bytes out or the number of anti-ESP tests"
	elseif
		read.floorPlaced + read.fillPlaced ~= after.recordsSent or read.floorCut + read.fillCut ~= after.recordsCut
	then
		return false, "The diagnostic received spurious counts from the first round's result"
	end

	-- All of Volt.mock's keys here are tables, including its client. Each tick hands a copy to the moderator too
	if read.realBlocks ~= 0 or read.botWithheld ~= TICKS or read.botBlocks ~= TICKS * 5 then
		return false, `The relay handed over {read.botBlocks} blocks, {read.botWithheld} of them withheld`
	elseif read.botFull == 0 or read.botFullBytes ~= read.botFull * 16 or read.botBytes > after.bytesOut then
		return false, "The relay's submissions lost full records or exceeded all Tread payloads together"
	elseif #off.blocks ~= #on.blocks or #off.withheld ~= #on.withheld then
		return false, "The server sent a different number of blocks during observation"
	end

	local why: string? = Lockstep.differ("The client's block", off.blocks, on.blocks, TICKS)
		or Lockstep.differ("The withheld frame", off.withheld, on.withheld, TICKS)

	return why == nil, why
end
