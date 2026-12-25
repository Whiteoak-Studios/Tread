--[[
    A fixed rate pair's relay schedule for the timing cases. Indices count
    opportunities, including skips. Times count elapsed simulation time in
    relay intervals, measured from the same zero.
--]]

--!strict
local RelayTime = {}

export type Rates = { simulation: number, relay: number }

RelayTime.rates = {
	{ simulation = 20, relay = 20 },
	{ simulation = 30, relay = 20 },
	{ simulation = 30, relay = 30 },
	{ simulation = 60, relay = 30 },
}

-- The simulation step on which the nth relay opportunity first becomes due
function RelayTime.step(rates: Rates, index: number): number
	return math.ceil(index * rates.simulation / rates.relay)
end

-- An unwrapped sample timestamp, on the same uniform timeline as a shot's render time
function RelayTime.at(rates: Rates, index: number): number
	return RelayTime.step(rates, index) * rates.relay / rates.simulation
end

--[[
    The unwrapped history coordinate of an instant between two samples.
    A sample can be late by less than one simulation step. The timestamps
    of the actual endpoints determine the fraction.
--]]

function RelayTime.index(rates: Rates, time: number): number
	local older: number = math.floor(time)
	if RelayTime.at(rates, older) > time then
		older -= 1
	end

	local from: number = RelayTime.at(rates, older)
	local to: number = RelayTime.at(rates, older + 1)

	return older + (time - from) / (to - from)
end

return RelayTime
