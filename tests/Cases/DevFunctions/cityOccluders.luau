--[[
    CityOccluders gives Workspace.TestContent.CityBlock.Occluders, and nil
    while any folder on that path is missing, an Occluders folder anywhere
    else on it among them
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Harness = require("../../Fixtures/DevServer/Harness")

-- A folder of a name in a parent
local function folder(name: string, parent: any): any
	local made: any = roblox.Instance.new("Folder")
	made.Name = name
	made.Parent = parent

	return made
end

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local server: any = loaded.game:GetService("ServerScriptService").Server
	local world: any = loaded.game:GetService("Workspace")
	local CityOccluders: any = loaded.require(server.Functions.CityOccluders)

	-- 1) No test content
	if CityOccluders() ~= nil then
		return false, "With no Workspace.TestContent, CityOccluders gave a folder"
	end

	-- 2) Test content holding an Occluders folder, but no city block
	local testContent: any = folder("TestContent", world)
	local stray: any = folder("Occluders", testContent)
	if CityOccluders() ~= nil then
		return false, "With no city block, CityOccluders gave the Occluders folder beside where it would be"
	end

	-- 3) The city block with no Occluders folder of its own
	local cityBlock: any = folder("CityBlock", testContent)
	if CityOccluders() ~= nil then
		return false, "With no Occluders folder in the city block, CityOccluders gave a folder"
	end

	-- 4) The whole path
	local occluders: any = folder("Occluders", cityBlock)
	local found: any = CityOccluders()
	if found ~= occluders then
		return false, `With the whole path there, CityOccluders gave {found and found:GetFullName()}`
	elseif found == stray then
		return false, "CityOccluders gave the Occluders folder outside the city block"
	end

	-- 5) The Occluders folder taken away again
	occluders.Parent = nil
	if CityOccluders() ~= nil then
		return false, "With the Occluders folder taken away, CityOccluders still gave one"
	end

	return true, nil
end
