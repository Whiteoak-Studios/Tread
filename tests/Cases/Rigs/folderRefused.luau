--[[
    A pool refuses a rigFolder that is neither the Workspace nor inside it,
    a folder parented nowhere, one in another service or a value that is no
    Instance, naming the setting
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out Instance

local Environment = require("../../Environment")

local RIGS: string = "src/Client/Rigs/init.luau"
local RIG: string = "tests/Fixtures/Rigs/Rig.luau"
local SETTING: string = "rigFolder" -- What the refusal names

return function (): (boolean, string | nil)
	-- The pool's game is one the case holds, so a folder can be put in one of its services
	local dataModel: any = roblox.Instance.new("DataModel")
	local Rigs = Environment.load(RIGS, nil, { globals = { game = dataModel } })
	local Rig = Environment.load(RIG)

	local nowhere: any = roblox.Instance.new("Folder")
	local stored: any = roblox.Instance.new("Folder")
	stored.Parent = dataModel:GetService("ReplicatedStorage")

	local refusals: { [string]: any } = {
		["a folder parented nowhere"] = nowhere,
		["a folder in ReplicatedStorage"] = stored,
		["a folder's name"] = "Characters",
	}

	for name: string, given: any in refusals do
		local settings: any = Rig.settings({})
		settings.rigFolder = given

		local made: boolean, problem: any = pcall(Rigs.new, settings, Rig.drawDistance, Rig.collision())
		if made then
			return false, `Rigs.new took {name} as its rigFolder`
		elseif not string.find(tostring(problem), SETTING, 1, true) then
			return false, `Rigs.new refused {name} without naming {SETTING}: {problem}`
		end
	end

	return true, nil
end
