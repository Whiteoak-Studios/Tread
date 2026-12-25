--[[
    A local sphere casts the hidden head's shadow while the whole sphere
    clears the final camera's near plane or its vertical field of view
--]]

--!strict
local HeadShadow = {}

local HALF: number = 0.5 -- Half a diameter, and half the near distance kept clear for rounding

local MARGIN: number = 0.05 -- Studs beyond the vertical edge of the view, for rounding and camera motion

-- The sphere never joins the rig's assembly, its joints or a cast
local function make(): Part
	local ball: Part = Instance.new("Part")
	ball.Name = "TreadHeadShadow"
	ball.Shape = Enum.PartType.Ball
	ball.Anchored = true
	ball.CanCollide = false
	ball.CanQuery = false
	ball.CanTouch = false
	ball.AudioCanCollide = false
	ball.CastShadow = true
	ball.Transparency = 0

	return ball
end

-- Keep the sphere for the next clear view, outside the model and its bounds
function HeadShadow.hide(ball: BasePart?)
	if ball and ball.Parent then
		ball.Parent = nil
	end
end

--[[
    Looking down at a shadow often puts part of the head in front of
    the near plane, but far above the top of the image. The signed
    distance to the nearer vertical field edge has to clear the whole
    sphere. If it does not, keep the head out of the scene.
--]]

local function outside(camera: Camera, center: Vector3, radius: number): boolean
	local view: CFrame = camera:GetRenderCFrame()
	local delta: Vector3 = center - view.Position
	local depth: number = delta:Dot(view.LookVector)
	if depth + radius < -HALF * camera.NearPlaneZ then
		return true
	end

	local halfAngle: number = math.rad(camera.FieldOfView) * HALF
	local height: number = math.abs(delta:Dot(view.UpVector))

	return height * math.cos(halfAngle) - depth * math.sin(halfAngle) > radius + MARGIN
end

--[[
    Follows the copy's animated head, even when the rig lies horizontal.
    A sphere inscribed in the head's box bounds the caster independently
    of any skinned face, hat or decal. The farthest point along the look
    is one radius past the center, whatever the pitch, roll or field of view.
    NearPlaneZ is negative in camera space, and the look points along -Z
--]]

function HeadShadow.update(ball: BasePart?, rig: Model, neck: AnimationConstraint, camera: Camera): BasePart?
	local attachment: Attachment? = neck.Attachment1
	local head: Instance? = attachment and attachment.Parent
	if head and head:IsA("BasePart") and head.CastShadow and head.Transparency == 0 and head:IsDescendantOf(rig) then
		local size: Vector3 = head.Size
		local diameter: number = math.min(size.X, size.Y, size.Z)
		local pose: CFrame = head.CFrame
		if outside(camera, pose.Position, HALF * diameter) then
			local caster: BasePart = ball or make()
			if not ball or caster.Size.X ~= diameter then
				caster.Size = Vector3.new(diameter, diameter, diameter)
			end
			caster.CFrame = pose
			if caster.Parent ~= rig then
				caster.Parent = rig
			end

			return caster
		end
	end

	HeadShadow.hide(ball)

	return ball
end

return HeadShadow
