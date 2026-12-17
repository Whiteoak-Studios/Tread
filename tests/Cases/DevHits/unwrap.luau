--[[
    A report's 6-bit sequence unwraps to the counter nearest the newest: up
    to one short of half the sequence's range past it reads ahead, and half
    or more reads as that far short of it, behind the newest
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")

local SEQUENCES: number = 64 -- The values the shared table's 6-bit shots.sequence field holds
local HALF: number = SEQUENCES / 2
local NEWEST: number = 100 -- The newest counter so far, past one wrap

-- A report's distance past the newest on the wire, and the counter it unwraps to
type Step = { past: number, counter: number }

local STEPS: { Step } = {
	{ past = HALF - 1, counter = NEWEST + HALF - 1 },
	{ past = HALF, counter = NEWEST - HALF },
	{ past = HALF + 1, counter = NEWEST - HALF + 1 },
	{ past = 0, counter = NEWEST },
	{ past = -1, counter = NEWEST - 1 },
}

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local Hits: any = loaded.require(loaded.game:GetService("ServerScriptService").Server.Hits)

	for _, step: Step in STEPS do
		local wire: number = (NEWEST + step.past) % SEQUENCES
		local counter: number = Hits.unwrap(NEWEST, wire)
		if counter ~= step.counter then
			return false,
				`Wire {wire}, {step.past} past the newest {NEWEST}, unwrapped to {counter}, not {step.counter}`
		end
	end

	return true, nil
end
