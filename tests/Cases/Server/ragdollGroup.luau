--[[
    Server.start registers the ragdolls' collision group and sets it never
    to collide with itself, and where the game registered it already, only
    sets it so
--]]

--!strict
local Rig = require("../../Fixtures/Server/Rig")

local GROUP: string = "TreadRagdoll" -- Constants.RAGDOLL_GROUP, as the design names it

return function (): (boolean, string | nil)
	local rig: Rig.Rig = Rig.new()
	local workspace: any = rig.globals.game:GetService("Workspace")
	if workspace:IsCollisionGroupRegistered(GROUP) then
		return false, `{GROUP} was registered before the server started, so the case proves nothing`
	end

	rig:start()

	if not workspace:IsCollisionGroupRegistered(GROUP) then
		return false, `Server.start left {GROUP} unregistered`
	elseif workspace:CollisionGroupsAreCollidable(GROUP, GROUP) then
		return false, `Server.start left {GROUP} colliding with itself`
	end

	-- A game that registered the group first, colliding with itself, has it set not to
	local registered: Rig.Rig = Rig.new()
	local other: any = registered.globals.game:GetService("Workspace")
	other:RegisterCollisionGroup(GROUP)
	registered:start()

	if other:CollisionGroupsAreCollidable(GROUP, GROUP) then
		return false, `Server.start left {GROUP}, which the game had registered, colliding with itself`
	end

	return true, nil
end
