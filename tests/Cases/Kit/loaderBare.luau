--[[
    A folder module the case mounted bare, mapped by the path its file had,
    is given the files beside its init.luau as children, as Rojo syncs them,
    and its sibling runs in the same require under the case's stand-ins
--]]

--!strict
local Rig = require("../../Fixtures/FolderModules/Rig")

return function (): (boolean, string | nil)
	local rig: Rig.Rig = Rig.new({ bare = true })
	local split: any = rig.load(rig.split)
	local sibling: any = rig.split:FindFirstChild("Sibling")

	if not sibling or sibling.ClassName ~= "ModuleScript" then
		return false, "The bare folder module was given no Sibling ModuleScript"
	elseif rig.split:FindFirstChild("init") then
		return false, "The folder module was given its own init.luau as a child"
	elseif split.sibling.network ~= rig.network then
		return false, "The sibling made for it met the real dev scope's client module, not the case's stand-in"
	end

	return true, nil
end
