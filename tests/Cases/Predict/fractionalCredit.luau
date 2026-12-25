--[[
    A game can pass a fractional rate or relay faster than simulation.
    Keep the sends of the original fractional clock, including its limit
    of one Move in any tick
--]]

--!strict
local Cadence = require("../../Trials/Cadence")

local TICKS: number = 1800
local RATES = {
	{ simulation = 30.5, relay = 20 },
	{ simulation = 30, relay = 19.5 },
	{ simulation = 30.75, relay = 20.5 },
	{ simulation = 20, relay = 30 },
}

return function (): (boolean, string | nil)
	for _, rates in RATES do
		local simulation, relay = rates.simulation, rates.relay
		local rig: any = Cadence.new(simulation, relay)
		rig.spawn(0)

		local due, calls = 0, 0
		for tick: number = 1, TICKS do
			due += relay / simulation
			if due >= 1 then
				due -= math.floor(due)
				calls += 1
			end

			rig.frames(1)
			if #rig.moves ~= calls or rig.samples ~= tick then
				return false, `{simulation}/{relay} tick {tick} sent {#rig.moves} Moves instead of {calls}`
			end
		end
	end

	return true, nil
end
