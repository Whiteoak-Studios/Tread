--[[
    The arm's start attribute takes a scenario and a whole-number seed, and
    refuses any other value before a run starts
--]]

--!strict
local Bridge = require("../../../dev/Arms/A0/Server/Bridge")

-- Values that each ask for a run, and the scenario and seed each asks for
local TAKEN: { { value: string, scenario: string, seed: number } } = {
	{ value = "S4 1", scenario = "S4", seed = 1 },
	{ value = "S3x300  12", scenario = "S3x300", seed = 12 },
	{ value = "S2\t-3", scenario = "S2", seed = -3 },
}

-- Values that ask for no run: a missing seed, a fraction, a word, an infinite seed, a third part, padding, nothing
local REFUSED: { string } = { "S4", "S4 1.5", "S4 one", "S4 1e999", "S4 1 2", " S4 1", "S4 1 ", "" }

return function (): (boolean, string | nil)
	for _, case in TAKEN do
		local scenario: string?, seed: number? = Bridge.parse(case.value)
		if scenario ~= case.scenario or seed ~= case.seed then
			return false, `"{case.value}" gave {scenario} and {seed}, not {case.scenario} and {case.seed}`
		end
	end

	for _, value: string in REFUSED do
		local scenario: string?, seed: number? = Bridge.parse(value)
		if scenario ~= nil or seed ~= nil then
			return false, `"{value}" was taken as {scenario} and {seed}`
		end
	end

	return true, nil
end
