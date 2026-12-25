--[[
    One window per point and one between points. Shift a slit across
    all rays, then challenge the inset and the moved origin.
--]]

--!strict
local Apertures = require("../../Trials/Apertures")

return function (): (boolean, string?)
	Apertures()
	return true, nil
end
