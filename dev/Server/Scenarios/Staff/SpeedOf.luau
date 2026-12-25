--[[
    How fast a state moves across the ground, its vertical speed left out,
    as the Slide scenario reads its bots' speed
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

return function (state: Tread.State): number
	local velocity: Vector3 = state.velocity

	return Vector3.new(velocity.X, 0, velocity.Z).Magnitude
end
