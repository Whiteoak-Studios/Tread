--[[
    The first-person shadow leaves for a view change, dress or hold, then
    returns with the same copy and stays out of the pool on its release
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out Instance

local Environment = require("../../Environment")
local Owner = require("../../Fixtures/Rigs/Owner")

local RIGS: string = "src/Client/Rigs/init.luau"
local RIG: string = "tests/Fixtures/Rigs/Rig.luau"
local NAME: string = "TreadHeadShadow"
local OWN: number = 1
local OTHER: number = 2
local HIDDEN: number = 1
local SHOWN: number = 0

return function (): (boolean, string | nil)
	local Rigs = Environment.load(RIGS)
	local Rig = Environment.load(RIG)
	local calls: { any } = {}
	local settings: any = Rig.settings(calls)
	local exposed: boolean = false
	local function inspect(rig: Model)
		if rig:FindFirstChild(NAME) then
			exposed = true
		end
	end
	settings.undress = inspect
	settings.hold = inspect

	local rigs = Rigs.new(settings, Rig.drawDistance, Rig.collision())
	local world: Model = rigs:checkout(OWN, {}, true)
	local copy: Model = calls[2].rig
	local watched: Model = rigs:checkout(OTHER, {})
	local head: any = Owner.find(copy, "Head")
	head.Transparency = 0
	copy.Parent = rigs._folder
	local camera: any = {
		NearPlaneZ = -0.1,
		GetRenderCFrame = function (): CFrame
			return head.CFrame * roblox.CFrame.new(0, 0, -2)
		end,
	}
	local view = rigs._firstPerson
	view:shadow(camera)
	local ball: any = copy:FindFirstChild(NAME)
	if not ball or world:FindFirstChild(NAME) or watched:FindFirstChild(NAME) then
		return false, "The caster must start on the copy alone"
	end

	rigs:show("arms", false)
	rigs:show("chest", false)
	if ball.Parent ~= copy then
		return false, "Hiding arms and chest took the head shadow too"
	end

	rigs:show("copy", false)
	if ball.Parent then
		return false, "Hiding the copy left the caster drawn"
	end
	view:shadow(camera)
	if ball.Parent then
		return false, "A clear camera brought back the caster on a hidden copy"
	end

	rigs:show("copy", true)
	view:shadow(camera)
	if ball.Parent ~= copy then
		return false, "The copy did not reuse its caster"
	end
	rigs:show("rig", true)
	view:shadow(camera)
	if ball.Parent or Owner.level(world, "Head") ~= SHOWN then
		return false, "The world view did not swap back to the real head"
	end
	rigs:show("rig", false)
	view:shadow(camera)
	rigs:watch(OTHER)
	view:shadow(camera)
	if ball.Parent or Owner.level(watched, "Head") ~= HIDDEN then
		return false, "Watching a rig left a caster or showed that rig's head"
	end

	rigs:watch(nil)
	view:shadow(camera)
	if ball.Parent ~= copy or Owner.level(watched, "Head") ~= SHOWN then
		return false, "Leaving the watched rig lost the caster or hid the watched rig"
	end
	Owner.wear(copy, "Hat", head, "Weld")
	rigs:dress(OWN, {})
	view:shadow(camera)
	rigs:hold(OWN, {})
	view:shadow(camera)
	if exposed or ball.Parent ~= copy or view._regions[ball] then
		return false, "The caster reached a game hook, joined the attire or was lost on refresh"
	elseif head.LocalTransparencyModifier ~= HIDDEN or Owner.level(copy, "Hat") ~= HIDDEN then
		return false, "The head or its attire showed after refresh"
	end

	view:shadow(nil)
	if ball.Parent then
		return false, "Losing the camera left the caster drawn"
	end
	view:shadow(camera)
	rigs:release(OWN)
	view:shadow(camera)
	if exposed or view._shadow or copy:FindFirstChild(NAME) or Owner.level(copy, "Head") ~= SHOWN then
		return false, "The copy kept a caster or a hidden head on release"
	end

	rigs:checkout(OWN, {}, true)
	local nextCopy: Model = rigs._copy.rig
	local nextHead: any = Owner.find(nextCopy, "Head")
	nextHead.Transparency = 0
	nextCopy.Parent = rigs._folder
	view:shadow(camera)
	if not view._shadow or view._shadow == ball or view._shadow.Parent ~= nextCopy then
		return false, "The next life did not get its own caster"
	end

	view:shadow(nil)
	rigs:destroy()
	if view._shadow or view._copy then
		return false, "Destroying the pool held onto a caster outside the rig or its copy"
	end

	return true, nil
end
