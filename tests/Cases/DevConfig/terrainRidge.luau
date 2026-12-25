--[[
    The private ridge leaves the native dev settings and include roots in
    place by default. Even explicit activation refuses to run outside an
    isolated Studio server
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")

local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local ATTRIBUTE: string = "TreadTerrainRidge"

local function folder(parent: any, name: string): any
	local result: any = roblox.Instance.new("Folder")
	result.Name = name
	result.Parent = parent

	return result
end

local function settings(value: any): { [string]: any }
	local loaded: Harness.Loaded = Harness.load()
	local workspace: any = loaded.game:GetService("Workspace")
	local content: any = folder(workspace, "TestContent")
	local city: any = folder(folder(content, "CityBlock"), "Occluders")
	local monuments: any = folder(folder(content, "Monuments"), "Occluders")
	workspace:SetAttribute(ATTRIBUTE, value)

	local dev: any = loaded.game:GetService("ServerScriptService").Server
	local antiEsp: any = loaded.require(dev.Config.Tread).antiEsp
	local include: { any } = antiEsp.include
	assert(
		#include == 3 and include[1] == city and include[2] == monuments and include[3] == workspace.Terrain,
		"The terrain switch changed the native include roots"
	)

	return antiEsp
end

return function (): (boolean, string | nil)
	if settings(nil).terrainBlocked or settings(false).terrainBlocked or settings("true").terrainBlocked then
		return false, "The private provider ran without an explicit opt-in"
	end

	local loaded: boolean, message: any = pcall(settings, true)
	if loaded or not string.find(tostring(message), "isolated local Studio server", 1, true) then
		return false, `Enabling the private route outside Studio gave {message}`
	end

	return true, nil
end
