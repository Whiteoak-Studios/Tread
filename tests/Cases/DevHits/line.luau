--[[
    A case's line shows the p50 ping, each rate to a tenth of a percent with
    the count it is over, each side's hits, the server's misses by reason in
    name order, and what lay outside the band or went unpaired
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")

local SEPARATOR: string = "; " -- Between the parts of one line

-- One line's inputs and the text worked out for them
type Line = { name: string, tally: { [string]: any }, pings: { number }, text: string }

local LINES: { Line } = {
	{
		-- 9 either side hit: 6 agreed, 1 client only, 1 server only, 1 other body; 8 the shooter saw hit of 10 paired
		name = "sample",
		tally = {
			paired = 10,
			lost = 1,
			unpaired = 3,
			either = 9,
			agree = 6,
			clientOnly = 1,
			serverOnly = 1,
			otherBody = 1,
			clientHits = 8,
			misses = { range = 2, cap = 1, history = 3 },
			outside = 2,
			eitherRate = 6 / 9,
			pairedRate = 6 / 10,
			clientRate = 6 / 8,
		},

		-- Seconds, out of order: 0.06 is the second of the four by nearest rank
		pings = { 0.08, 0.04, 0.1, 0.06 },

		text = table.concat({
			"HitAgreement sample: ping p50 60 ms over 4 reads",
			"agreement 66.7% of 9 either side hit, 60.0% of 10 paired, 75.0% of 8 the shooter saw hit",
			"6 agreed, 1 client only, 1 server only, 1 other body",
			"server misses cap 1, history 3, range 2",
			"2 outside the band, 1 reports and 3 results unpaired",
		}, SEPARATOR),
	},
	{
		-- Nothing paired and no ping read: no rate, no miss and a ping of 0
		name = "empty",
		tally = {
			paired = 0,
			lost = 0,
			unpaired = 0,
			either = 0,
			agree = 0,
			clientOnly = 0,
			serverOnly = 0,
			otherBody = 0,
			clientHits = 0,
			misses = {},
			outside = 0,
		},

		pings = {},

		text = table.concat({
			"HitAgreement empty: ping p50 0 ms over 0 reads",
			"agreement - of 0 either side hit, - of 0 paired, - of 0 the shooter saw hit",
			"0 agreed, 0 client only, 0 server only, 0 other body",
			"server misses none",
			"0 outside the band, 0 reports and 0 results unpaired",
		}, SEPARATOR),
	},
}

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local Hits: any = loaded.require(loaded.game:GetService("ServerScriptService").Server.Hits)

	for _, line: Line in LINES do
		local text: string = Hits.line(line.name, line.tally, line.pings)
		if text ~= line.text then
			return false, `The {line.name} line read "{text}", not "{line.text}"`
		end
	end

	return true, nil
end
