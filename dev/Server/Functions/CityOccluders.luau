--[[
    The city block's occluder folder, which the dev game's anti-ESP casts
    against, nil while the place has none
--]]

--!strict
local Workspace = game:GetService("Workspace")

return function (): Instance?
	local testContent: Instance? = Workspace:FindFirstChild("TestContent")
	local cityBlock: Instance? = testContent and testContent:FindFirstChild("CityBlock")

	return cityBlock and cityBlock:FindFirstChild("Occluders")
end
