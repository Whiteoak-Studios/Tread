--[[
    Every prefix of a two-minute owner trace has the server's exact send
    count, even across a command number wrap. Every Move carries the new
    commands since the last send and up to two repeats
--]]

--!strict
local Cadence = require("../../Trials/Cadence")

local SECONDS: number = 120
local WRAP: number = 2 ^ 16
local START: number = WRAP - 16
local REPEATS: number = 2
local RATES = {
	{ simulation = 30, relay = 20 },
	{ simulation = 20, relay = 20 },
	{ simulation = 30, relay = 30 },
	{ simulation = 60, relay = 30 },
}

return function (): (boolean, string | nil)
	for _, rates in RATES do
		local simulation, relay = rates.simulation, rates.relay
		local rig: any = Cadence.new(simulation, relay)
		rig.spawn(START)

		local previous: number = 0
		for tick: number = 1, simulation * SECONDS do
			local before: number = #rig.moves
			rig.frames(1)
			local due: number = math.floor(tick * relay / simulation)
			if #rig.moves ~= due or rig.samples ~= tick then
				return false, `{simulation}/{relay} tick {tick} sent {#rig.moves} of {due} from {rig.samples} samples`
			end

			if due > before then
				local move: any = rig.moves[due]
				local count: number = math.min(tick, tick - previous + REPEATS)
				if move.count ~= count or move.newest ~= (START + tick) % WRAP then
					return false, `At {tick} the Move held {move.count} commands through {move.newest}`
				end

				previous = tick
			end
		end
	end

	return true, nil
end
