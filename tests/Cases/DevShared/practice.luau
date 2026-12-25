--[[
    The optional local course has its own water rectangle and blocked
    ledge. The original dev city has neither and needs no new objects.
--]]

--!strict
local Harness = require("../../Fixtures/DevShared/Harness")

return function (): (boolean, string?)
	local city: any = Harness.load()
	local practice: any = Harness.load(true)
	local water: any = practice.shared.water
	if city.shared.water or #city.shared.step.mantleExclude ~= 1 then
		return false, "The original dev place gained practice geometry"
	elseif not water or water(0, 0) ~= 10 or water(30, 20) ~= 10 or water(-1, 0) or water(30, 21) then
		return false, "The local practice pool ignored its bounds"
	elseif practice.shared.step.mantleExclude[2] ~= practice.content.PracticeRock then
		return false, "The practice rock and its descendants can be mantled"
	end

	local second: any = Harness.load(true)
	if practice.Config.hash(practice.shared) ~= second.Config.hash(second.shared) then
		return false, "The two practice realms disagree on shared settings"
	end

	return true, nil
end
