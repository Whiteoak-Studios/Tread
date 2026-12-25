--[[
    Only a client requesting a head shadow checks the current camera at
    the end of the render bindings and skips it while viewing another body
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Handle = require("../../Fixtures/Client/Handle")

local CAMERA: number = roblox.Enum.RenderPriority.Camera.Value + 1
local LAST: number = roblox.Enum.RenderPriority.Last.Value

return function (): (boolean, string | nil)
	local bad = Handle.new({ start = false })
	bad.client.firstPerson.headShadow = "yes"
	local accepted: boolean, reason: any = pcall(bad.start)
	if accepted or not string.find(tostring(reason), "client.firstPerson.headShadow", 1, true) then
		return false, `The client did not refuse a string by key, got {reason}`
	end

	local off = Handle.new({ start = false })
	off.client.firstPerson.headShadow = false
	off.start()
	if #off.bindings ~= 1 then
		return false, "Turning off head shadows added a render binding"
	end

	local rig = Handle.new({ start = false })
	rig.client.firstPerson.headShadow = true
	local client = rig.start()
	if #rig.bindings ~= 2 or rig.bindings[2].priority ~= LAST then
		return false, "The head shadow did not run at Last priority"
	end

	local dataModel: any = rig.globals.game
	local world = dataModel:GetService("Workspace")
	local vr = dataModel:GetService("VRService")
	vr.VREnabled = false
	local calls: number = 0
	local seen: Camera? = nil
	client._rigs._firstPerson = {
		shadow = function (_: any, camera: Camera?)
			calls += 1
			seen = camera
		end,
	}
	local nextCamera: Camera = roblox.Instance.new("Camera")
	dataModel:GetService("RunService"):BindToRenderStep("View", CAMERA, function ()
		world.CurrentCamera = nextCamera
	end)

	rig.frames(1)
	if calls ~= 1 or seen ~= nextCamera then
		return false, "The shadow missed the camera placed after the owner's frame"
	end
	nextCamera = roblox.Instance.new("Camera")
	rig.frames(1)
	if calls ~= 2 or seen ~= nextCamera then
		return false, "The shadow used the previous frame's camera"
	end

	vr.VREnabled = true
	rig.frames(1)
	if calls ~= 3 or seen then
		return false, "The shadow kept a single eye's camera for VR"
	end

	vr.VREnabled = false
	client._playback = { frame = function () end }
	rig.frames(1)
	if calls ~= 4 or seen then
		return false, "Playback did not withdraw the owner's caster"
	end

	client._playback = nil
	rig.frames(1)
	if calls ~= 5 or seen ~= nextCamera then
		return false, "Returning to the owner's view did not resume the camera check"
	end

	return true, nil
end
