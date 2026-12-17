--[[
    How many overlap probe cameras Workspace holds, the running world's own
    among them
--]]

--!strict
local Workspace = game:GetService("Workspace")

return function (): number
	local count: number = 0
	for _, child: Instance in Workspace:GetChildren() do
		if child.Name == "TreadProbe" then -- The name Tread's engine casts give each probe's camera
			count += 1
		end
	end

	return count
end
