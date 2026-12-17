--[[
    Across gives how far apart two points are across the ground, either way
    round, their heights left out, so a point straight above another is
    none across from it
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Harness = require("../../Fixtures/DevServer/Harness")

-- Worked by hand: 3 studs along X and 4 along Z, so 5 across, whatever the 25 studs of height between them
local FROM: any = roblox.Vector3.new(1, 5, 2)
local TO: any = roblox.Vector3.new(4, -20, 6)
local APART: number = 5
local ABOVE: any = roblox.Vector3.new(1, 35, 2) -- Straight above FROM

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local server: any = loaded.game:GetService("ServerScriptService").Server
	local Across: any = loaded.require(server.Functions.Across)

	local there: number = Across(FROM, TO)
	local back: number = Across(TO, FROM)
	local up: number = Across(FROM, ABOVE)

	if there ~= APART or back ~= APART then
		return false, `Across gave {there} one way and {back} the other, not {APART} both`
	elseif up ~= 0 then
		return false, `Across gave {up} between a point and one straight above it, not 0`
	end

	return true, nil
end
