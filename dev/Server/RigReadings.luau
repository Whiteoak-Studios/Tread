--[[
    The Rigs scenario's readings of a posed rig: the turn between two
    CFrames, the waist, the left foot, the tracks playing, a frozen ragdoll
    and what a foot off its step was planted from, and the clips it plays
--]]

--!strict
local AnimationClipProvider = game:GetService("AnimationClipProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Rig = require(ServerScriptService.Fixtures.Rigs.Rig)
local State = require(ReplicatedStorage.Packages.Tread.Step.State)

local FIXTURE_HEIGHT: number = require(ServerScriptService.Server.Config.Rigs).height
local CLIP_LENGTH: number = require(ServerScriptService.Server.Config.Rigs).clipLength
local MARKER_VALUE: string = require(ServerScriptService.Server.Config.Rigs).marker.value
local LISTED: string = require(ServerScriptService.Server.Config.Rigs).listed

-- The left leg's joints the bend turns, by their logical names
local LEFT_LEG: { string } = { "LeftHip", "LeftKnee", "LeftAnkle" }

type Collision = State.Collision

local RigReadings = {}

--[[
    The largest angle any axis turns between two CFrames, from the chord
    between the axes, exact near zero
--]]

local function degrees(from: CFrame, to: CFrame): number
	local chord: number = math.max(
		(from.XVector - to.XVector).Magnitude,
		(from.YVector - to.YVector).Magnitude,
		(from.ZVector - to.ZVector).Magnitude
	)

	return math.deg(2 * math.asin(math.min(chord / 2, 1)))
end

RigReadings.degrees = degrees

--[[
    A looping clip, registered for this session, swinging the thighs by
    swing each way, with the marker at its middle keyframe when one is given
--]]

function RigReadings.clip(swing: number, marker: string?): Animation
	local sequence: KeyframeSequence = Instance.new("KeyframeSequence")
	sequence.Loop = true

	local times: { number } = { 0, CLIP_LENGTH / 2, CLIP_LENGTH }
	for index: number, time: number in times do
		local keyframe: Keyframe = Instance.new("Keyframe")
		keyframe.Time = time

		local root: Pose = Instance.new("Pose")
		root.Name = "HumanoidRootPart"
		root.Weight = 0
		local hips: Pose = Instance.new("Pose")
		hips.Name = "LowerTorso"
		root:AddSubPose(hips)

		-- The middle keyframe swings the other way
		local direction: number = index == 2 and -1 or 1
		local left: Pose = Instance.new("Pose")
		left.Name = "LeftUpperLeg"
		left.CFrame = CFrame.Angles(swing * direction, 0, 0)
		hips:AddSubPose(left)
		local right: Pose = Instance.new("Pose")
		right.Name = "RightUpperLeg"
		right.CFrame = CFrame.Angles(-swing * direction, 0, 0)
		hips:AddSubPose(right)

		keyframe:AddPose(root)

		if marker and index == 2 then
			local reached: KeyframeMarker = Instance.new("KeyframeMarker")
			reached.Name = marker
			reached.Value = MARKER_VALUE
			keyframe:AddMarker(reached)
		end

		sequence:AddKeyframe(keyframe)
	end

	local animation: Animation = Instance.new("Animation")
	animation.AnimationId = AnimationClipProvider:RegisterAnimationClip(sequence)

	return animation
end

--[[
    The upper torso's place in the lower torso's space, which the waist's
    layer turns
--]]

function RigReadings.waist(rig: Model): CFrame
	local lower = rig:FindFirstChild("LowerTorso") :: BasePart
	local upper = rig:FindFirstChild("UpperTorso") :: BasePart

	local relative: CFrame = lower.CFrame:ToObjectSpace(upper.CFrame)

	return relative
end

--[[
    How high a rig's left foot stands
--]]

local function footHeight(rig: Model): number
	return (rig:FindFirstChild("LeftFoot") :: BasePart).Position.Y
end

RigReadings.footHeight = footHeight

--[[
    An instance's full name, or nil when there is none
--]]

local function named(instance: Instance?): string
	return instance and instance:GetFullName() or "nil"
end

--[[
    A number written to three decimal places
--]]

local function round(value: number): string
	return string.format("%.3f", value)
end

RigReadings.round = round

--[[
    What rig A's left foot was planted from, for a foot that left the step:
    the step's own ray cast where the pool casts it, how far the bend turns
    each joint of the left leg, the foot before its first step and now, and
    the tracks playing
--]]

function RigReadings.planting(rig: Model, collision: Collision, before: number): string
	local template: Model = Rig.template()
	local templateRoot = template.PrimaryPart :: BasePart
	local templateFoot = template:FindFirstChild("LeftFoot") :: BasePart
	local reach: number = templateRoot.Position.Y
	local offset: Vector3 = templateRoot.CFrame:PointToObjectSpace(templateFoot.Position)

	local root = rig.PrimaryPart :: BasePart
	local at: Vector3 = root.CFrame:PointToWorldSpace(offset)
	local hit: State.Hit? =
		collision.ray(vector.create(at.X, FIXTURE_HEIGHT + reach, at.Z), vector.create(0, -2 * reach, 0))
	local seen: string = "nil"
	if hit then
		seen = `{named(hit.instance)} at height {hit.position.y}`
	end

	-- How far each joint of the left leg turns from its rest, as the last step left it
	local turns: { string } = {}
	for _, logical: string in LEFT_LEG do
		local joint = rig:FindFirstChild(Rig.joints[logical], true) :: AnimationConstraint
		table.insert(turns, `{logical} {round(degrees(CFrame.identity, joint.Transform))} deg`)
	end

	local controller = rig:FindFirstChildOfClass("AnimationController") :: AnimationController
	local animator = controller:FindFirstChildOfClass("Animator") :: Animator
	local playing: { string } = {}
	for _, track: AnimationTrack in animator:GetPlayingAnimationTracks() do
		table.insert(playing, `{track.Animation and track.Animation.AnimationId} weight {track.WeightCurrent}`)
	end

	local tracks: string = #playing > 0 and table.concat(playing, LISTED) or "none"
	local feet: string = `foot {before} after the first pose, {footHeight(rig)} now`

	return `ray hit {seen}; turned {table.concat(turns, LISTED)}; {feet}; tracks playing: {tracks}`
end

--[[
    Whether a rig plays a track of the animation
--]]

function RigReadings.plays(rig: Model, animation: Animation): boolean
	local controller = rig:FindFirstChildOfClass("AnimationController") :: AnimationController
	local animator = controller:FindFirstChildOfClass("Animator") :: Animator
	for _, track: AnimationTrack in animator:GetPlayingAnimationTracks() do
		if track.Animation == animation then
			return true
		end
	end

	return false
end

--[[
    Whether a ragdoll has frozen: every part anchored and its machinery gone
--]]

function RigReadings.frozen(rig: Model): boolean
	for _, item: Instance in rig:GetDescendants() do
		if item:IsA("BasePart") and not item.Anchored then
			return false
		end

		local machinery: boolean = item:IsA("AnimationConstraint")
			or item:IsA("BallSocketConstraint")
			or item:IsA("AnimationController")
		if machinery then
			return false
		end
	end

	return true
end

return RigReadings
