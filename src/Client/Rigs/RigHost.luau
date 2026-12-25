--[[
    Readies a single animation host on the rig template. Rigs that leave
    the scene on each hide get their own rendering cluster. Tread still
    owns movement, collision, health and every animation.
--]]

--!strict
local RigHost = {}

--[[
    A Humanoid groups the moving meshes of one character together. Its
    Animator has to live under it from the start. An AnimationController
    beside it can load the tracks without ever posing the joints.
--]]

function RigHost.install(template: Model, recycle: boolean)
	local existing: AnimationController? = template:FindFirstChildOfClass("AnimationController")
	if recycle then
		if existing then
			existing:Destroy()
		end

		local host: Humanoid = Instance.new("Humanoid")
		host.EvaluateStateMachine = false
		host.AutomaticScalingEnabled = false
		host.AutoRotate = false
		host.BreakJointsOnDeath = false
		host.RequiresNeck = false
		host.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		host.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		Instance.new("Animator").Parent = host
		host.Parent = template
		return
	end

	local controller: AnimationController = existing or Instance.new("AnimationController")
	controller.Parent = template
	if not controller:FindFirstChildOfClass("Animator") then
		Instance.new("Animator").Parent = controller
	end
end

return RigHost
