--[[
    The kit's mount takes a tool that is a folder holding an init.luau as
    one ModuleScript with the folder's other files its children, each run in
    the kit's require under the kit's stand-ins
--]]

--!strict
local Handle = require("../../Fixtures/Client/Handle")
local Kit = require("../../Fixtures/Exploits/Kit")

local TOOLS: string = "tests/Fixtures/FolderModules/Tools"

return function (): (boolean, string | nil)
	local mounted: Kit.Mounted = Kit.mount(Handle.new(), TOOLS)
	local split: any = mounted.exploits:FindFirstChild("Split")
	local sibling: any = split and split:FindFirstChild("Sibling")

	if not split or split.ClassName ~= "ModuleScript" then
		return false, `The folder tool was mounted as {split and split.ClassName}, not one ModuleScript`
	elseif not sibling or sibling.ClassName ~= "ModuleScript" or split:FindFirstChild("init") then
		return false, "The folder tool's children are not the files beside its init.luau"
	end

	local network: any = mounted.require(split).sibling.network
	if type(network) ~= "table" or network.report == nil then
		return false, "The folder tool's sibling did not meet the kit's stand-in for the dev scope's client module"
	end

	return true, nil
end
