--[[
    Adaptive queries must preserve movement lead, posture and lying
    coverage. The control reads the same scheduled segments.
--]]

--!strict
local DirectedAim = require("../../Trials/DirectedAim")

return function (): (boolean, string?)
	DirectedAim.motion()
	return true, nil
end
