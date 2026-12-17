--[[
    A client's ragdoll never registers the ragdolls' collision group: while
    the server hasn't, its parts stay out of it and the first ragdoll alone
    warns, and once it has, the next ragdoll's parts join it
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Environment = require("../../Environment")

local RAGDOLL: string = "src/Client/Rigs/Ragdoll.luau"
local GROUP: string = "TreadRagdoll" -- Constants.RAGDOLL_GROUP, as the design names it
local DEFAULT: string = "Default" -- The group a part starts in

-- A bodies block whose first settle check comes long after the case ends, with no joint but Root to limit
local BODIES: { [string]: any } = {
	radius = 50,
	late = 1,
	minSeconds = 60,
	maxSeconds = 120,
	check = 1,
	settleSpeed = 0.5,
	pushSpeed = 0,
	pushUpBias = 0,
	jointLimits = {},
}

-- A rig of a root and a torso on its Root joint, which is all a ragdoll with no limited joint touches
local function rig(): (any, { [string]: any }, any)
	local model: any = roblox.Instance.new("Model")
	local root: any = roblox.Instance.new("Part")
	root.Parent = model
	local torso: any = roblox.Instance.new("Part")
	torso.Parent = model

	local attachment0: any = roblox.Instance.new("Attachment")
	attachment0.Parent = root
	local attachment1: any = roblox.Instance.new("Attachment")
	attachment1.Parent = torso

	local joint: any = roblox.Instance.new("AnimationConstraint")
	joint.Attachment0 = attachment0
	joint.Attachment1 = attachment1
	joint.Parent = torso

	return model, { Root = joint }, torso
end

return function (): (boolean, string | nil)
	local dataModel: any = roblox.Instance.new("DataModel")
	local workspace: any = dataModel:GetService("Workspace")
	local warnings: { string } = {}

	local Ragdoll: any = Environment.load(RAGDOLL, nil, {
		globals = {
			game = dataModel,

			warn = function (message: string)
				table.insert(warnings, message)
			end,
		},
	})

	local bodies: { any } = {}
	for _ = 1, 2 do
		local model: any, joints: { [string]: any }, torso: any = rig()
		table.insert(bodies, Ragdoll.start(model, joints, torso, BODIES, vector.zero))

		if torso.CollisionGroup ~= DEFAULT then
			return false, `With {GROUP} unregistered a ragdoll put its torso in {torso.CollisionGroup}`
		end
	end

	if workspace:IsCollisionGroupRegistered(GROUP) then
		return false, `A client's ragdoll registered {GROUP}, which only the server may`
	elseif #warnings ~= 1 then
		return false, `Two ragdolls with {GROUP} unregistered warned {#warnings} times, not once`
	end

	-- The server's registration, which the client's next ragdoll finds
	workspace:RegisterCollisionGroup(GROUP)
	local model: any, joints: { [string]: any }, torso: any = rig()
	table.insert(bodies, Ragdoll.start(model, joints, torso, BODIES, vector.zero))

	for _, body: any in bodies do
		Ragdoll.stop(body)
	end

	if torso.CollisionGroup ~= GROUP then
		return false, `With {GROUP} registered a ragdoll left its torso in {torso.CollisionGroup}`
	elseif #warnings ~= 1 then
		return false, `A ragdoll with {GROUP} registered warned, {#warnings} warnings in all`
	end

	return true, nil
end
