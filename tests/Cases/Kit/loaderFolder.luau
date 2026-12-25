--[[
    A module mapped by the path its file had before it became a folder runs
    from the folder's init.luau, and its sibling, already mounted, runs in
    the same require under the case's stand-ins and globals, not the fallback
--]]

--!strict
local Rig = require("../../Fixtures/FolderModules/Rig")

return function (): (boolean, string | nil)
	local rig: Rig.Rig = Rig.new({ bare = false })
	local split: any = rig.load(rig.split)

	if split.sibling.network ~= rig.network then
		return false, "The sibling met the real dev scope's client module, not the case's stand-in"
	elseif split.sibling.random ~= rig.random then
		return false, "The sibling ran without the globals the case handed the require"
	end

	return true, nil
end
