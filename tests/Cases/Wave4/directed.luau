--[[
    Opposite views of the same wall may disagree. Each comparison
    must preserve that direction's answer.
--]]

--!strict
local DirectedAim = require("../../Trials/DirectedAim")

return function (): (boolean, string?)
	DirectedAim.walls()
	return true, nil
end
