--[[
    Only a sphere clear of the camera can cast the hidden head's shadow,
    even when the head swims sideways or the view turns around in one frame
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Environment = require("../../Environment")
local Owner = require("../../Fixtures/Rigs/Owner")

local FIRST_PERSON: string = "src/Client/Rigs/FirstPerson.luau"
local NAME: string = "TreadHeadShadow"
local HIDDEN: number = 1
local HALF: number = 0.5
local PLANES: { number } = { -0.1, -0.5 } -- The nearest and farthest camera planes, in studs
local SIZE: Vector3 = roblox.Vector3.new(1.3, 1.2, 1.4)
local DIAMETER: number = SIZE.Y
local TOLERANCE: number = 1e-4 -- Studs, for a size read back from a Part

return function (): (boolean, string | nil)
	local FirstPerson = Environment.load(FIRST_PERSON)
	local world: Model, copy: Owner.Copy = Owner.rigs()
	local head: any = Owner.find(copy.rig, "Head")
	head.Transparency = 0
	head.Size = SIZE
	head.CFrame = roblox.CFrame.new(0, 0, 1)
	local view = FirstPerson.new()
	view:build(world, copy)
	local pose: CFrame = roblox.CFrame.identity
	local camera: any = {
		NearPlaneZ = PLANES[1],
		FieldOfView = 70,
		GetRenderCFrame = function (): CFrame
			return pose
		end,
	}

	view:shadow(camera)
	if copy.rig:FindFirstChild(NAME) then
		return false, "A copy still waiting for its draw has a shadow"
	end

	copy.rig.Parent = roblox.Instance.new("Folder")
	view:shadow(camera)
	local ball: any = copy.rig:FindFirstChild(NAME)
	if not ball or ball.Shape ~= roblox.Enum.PartType.Ball or ball.CFrame ~= head.CFrame then
		return false, "A clear view left the copy without a sphere at the head"
	elseif (ball.Size - roblox.Vector3.new(DIAMETER, DIAMETER, DIAMETER)).Magnitude > TOLERANCE then
		return false, `The caster had size {ball.Size} for diameter {DIAMETER}`
	elseif ball.Transparency ~= 0 or not ball.CastShadow then
		return false, "The caster was transparent or had shadows turned off"
	elseif not ball.Anchored or ball.CanCollide or ball.CanQuery or ball.CanTouch or ball.AudioCanCollide then
		return false, "The caster took part in physics, a query, touch or audio"
	end

	-- Every pitch from straight down to straight up at each quarter turn, with a rolled camera
	for _, plane: number in PLANES do
		camera.NearPlaneZ = plane
		for yaw: number = 0, 270, 90 do
			for pitch: number = -90, 90, 5 do
				pose = roblox.CFrame.fromOrientation(math.rad(pitch), math.rad(yaw), math.rad(15))
				view:shadow(camera)
				local caster: Instance? = copy.rig:FindFirstChild(NAME)
				local front: number = (head.CFrame.Position - pose.Position):Dot(pose.LookVector) + DIAMETER * HALF
				local point: Vector3 = pose:PointToObjectSpace(head.CFrame.Position)
				local halfAngle: number = math.rad(camera.FieldOfView / 2)
				local height: number = math.abs(point.Y) - math.tan(halfAngle) * -point.Z
				local touches: boolean = height * math.cos(halfAngle) <= DIAMETER * HALF
				if caster and (caster ~= ball or (front >= -plane and touches)) then
					return false, `The shadow changed or entered the view at pitch {pitch}, yaw {yaw}, plane {plane}`
				elseif not caster and front < 0 then
					return false, `A head entirely behind the eye lost its shadow at pitch {pitch}, yaw {yaw}`
				elseif head.LocalTransparencyModifier ~= HIDDEN then
					return false, "The actual head became visible"
				end
			end
		end
	end

	-- The eye looks down at its own shadow. A wide enough field can bring that same sphere into view.
	camera.NearPlaneZ = PLANES[1]
	pose = roblox.CFrame.fromOrientation(math.rad(-90), 0, 0)
	view:shadow(camera)
	if not ball.Parent then
		return false, "Looking straight down lost the clearly offscreen head"
	end

	camera.FieldOfView = 120
	view:shadow(camera)
	if ball.Parent then
		return false, "Widening the view exposed the top of the shadow caster"
	end

	camera.FieldOfView = 70
	-- A horizontal swimmer has a new head pose and size, with the same camera looking toward -Z
	pose = roblox.CFrame.identity
	head.CFrame = roblox.CFrame.new(1, -1, 2) * roblox.CFrame.Angles(-math.pi / 2, 0, 0)
	head.Size = roblox.Vector3.new(1, 2, 2)
	view:shadow(camera)
	if ball.Parent ~= copy.rig or ball.CFrame ~= head.CFrame or ball.Size ~= roblox.Vector3.one then
		return false, "The caster missed the swimmer's head pose or size"
	end

	pose = roblox.CFrame.new(head.CFrame.Position)
	view:shadow(camera)
	if ball.Parent then
		return false, "The caster stayed when the eye moved inside it"
	end

	pose = roblox.CFrame.identity
	head.CastShadow = false
	view:shadow(camera)
	if ball.Parent then
		return false, "A head whose shadows are disabled cast one"
	end

	head.CastShadow = true
	head.Transparency = HIDDEN
	view:shadow(camera)
	if ball.Parent then
		return false, "A head hidden by the game's own transparency cast a shadow"
	end

	view:release()

	return true, nil
end
