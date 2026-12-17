--[[
    ProbeCameras counts the children of Workspace named TreadProbe, none at
    first, leaving out every other child and a TreadProbe further down
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Harness = require("../../Fixtures/DevServer/Harness")

local PROBE: string = "TreadProbe" -- The name Tread's engine casts give each probe's camera
local PROBES: number = 2 -- The probes made straight in Workspace

--[[
    An instance of a class, named and parented
--]]

local function create(className: string, name: string, parent: any): any
	local instance: any = roblox.Instance.new(className)
	instance.Name = name
	instance.Parent = parent

	return instance
end

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local server: any = loaded.game:GetService("ServerScriptService").Server
	local world: any = loaded.game:GetService("Workspace")
	local ProbeCameras: any = loaded.require(server.Functions.ProbeCameras)

	-- 1) No probe yet, a camera of another name already there
	create("Camera", "Camera", world)
	local before: number = ProbeCameras()
	if before ~= 0 then
		return false, `With only a camera of another name in Workspace, ProbeCameras gave {before}`
	end

	-- 2) Two probes beside three children of other names, one a folder holding a probe of its own, so neither the
	-- other children's count nor every probe's equals the probes straight in Workspace
	local folder: any = create("Folder", "TestContent", world)
	create("Camera", PROBE, folder)
	create("Part", "Baseplate", world)
	for _ = 1, PROBES do
		create("Camera", PROBE, world)
	end

	local counted: number = ProbeCameras()
	if counted ~= PROBES then
		return false, `With {PROBES} probes in Workspace and one in a folder there, ProbeCameras gave {counted}`
	end

	return true, nil
end
