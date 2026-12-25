--[[
    The dev client's two temporary R15 turns. The inside foot steps out
    first and the other catches up as Tread turns the drawn root
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local ANGLE: number = 45 -- Degrees per turn, positive to the left
local LENGTH: number = 0.4 -- Seconds
local INTERVALS: number = 12 -- Keyed at 30 Hz, six intervals per step
local RADIUS: number = 0.5 / 2.4 -- Hip offset as a fraction of leg length on the R15 fixture
local LEAD: number = math.rad(21) -- Half the knee bend at the top of the first step
local FOLLOW: number = math.rad(18) -- A lower step as the back foot comes around
local OUT: number = math.rad(2) -- Extra hip roll to clear the standing foot
local TOE: number = math.rad(4) -- Toe down on the way up and up on the way down
local LEFT: number = 1
local RIGHT: number = -1

local TurnClips = {}

-- The same turn curve as the drawn root, sampled once for the body and once for each foot
local function turn(t: number): number
	return t * t * (3 - 2 * t)
end

-- The root and lower torso only join the two legs in the pose tree
local function pose(parent: Instance, name: string, rotation: CFrame?): Pose
	local part: Pose = Instance.new("Pose")
	part.Name = name
	part.Weight = rotation and 1 or 0
	part.CFrame = rotation or CFrame.identity
	part.Parent = parent

	return part
end

--[[
    Each foot turns through the whole arc in half the clip. Its local yaw
    cancels the body's turn while it stands. In the foot's facing, reach
    back and out from the moving hip to keep the ankle over that spot
--]]

local function leg(hips: Pose, side: number, direction: number, t: number)
	local name: string = side == LEFT and "Left" or "Right"
	local first: boolean = side == direction
	local step: number = first and math.min(2 * t, 1) or math.max(2 * t - 1, 0)
	local yaw: number = direction * math.rad(ANGLE) * (turn(step) - turn(t))
	local facing: CFrame = CFrame.Angles(0, yaw, 0)

	local lift: number = math.sin(math.pi * step) ^ 2
	local bend: number = (first and LEAD or FOLLOW) * lift
	local reach: number = -side * RADIUS / math.cos(bend) -- Left hip lies on negative X
	local pitch: number = math.asin(reach * math.sin(yaw))
	local roll: number = math.asin(reach * (1 - math.cos(yaw)) / math.cos(pitch)) - side * OUT * lift

	-- Split the bend about the hip-to-ankle line, then level the sole as it lands
	local hip: CFrame = facing * CFrame.Angles(0, 0, roll) * CFrame.Angles(pitch + bend, 0, 0)
	local knee: CFrame = CFrame.Angles(-2 * bend, 0, 0)
	local toe: number = -TOE * math.sin(2 * math.pi * step) * lift
	local ankle: CFrame = (hip * knee):Inverse() * facing * CFrame.Angles(toe, 0, 0)
	local thigh: Pose = pose(hips, `{name}UpperLeg`, hip)
	local shin: Pose = pose(thigh, `{name}LowerLeg`, knee)
	pose(shin, `{name}Foot`, ankle)
end

local function clip(provider: AnimationClipProvider, direction: number): Animation
	local sequence: KeyframeSequence = Instance.new("KeyframeSequence")
	sequence.Name = direction == LEFT and "TurnLeft" or "TurnRight"
	sequence.Loop = false
	sequence.Priority = Enum.AnimationPriority.Action

	for index: number = 0, INTERVALS do
		local t: number = index / INTERVALS
		local frame: Keyframe = Instance.new("Keyframe")
		frame.Time = t * LENGTH

		local root: Pose = pose(frame, "HumanoidRootPart", nil)
		local hips: Pose = pose(root, "LowerTorso", nil)
		leg(hips, LEFT, direction, t)
		leg(hips, RIGHT, direction, t)
		frame.Parent = sequence
	end

	local animation: Animation = Instance.new("Animation")
	animation.Name = sequence.Name
	animation.AnimationId = provider:RegisterAnimationClip(sequence)

	return animation
end

local function pair(): Tread.TurnSteps
	local provider = game:GetService("AnimationClipProvider")
	return { left = clip(provider, LEFT), right = clip(provider, RIGHT), angle = ANGLE }
end

--[[
    Registers both clips once at client startup. The IDs last only for
    this Studio session. A failed registration leaves turn steps off
--]]

function TurnClips.register(enabled: boolean): Tread.TurnSteps?
	if not enabled or not RunService:IsStudio() then
		return nil
	end

	local ok: boolean, result = pcall(pair)
	if not ok then
		warn(`The dev client skipped its turn clips because registration failed. {result}`)
		return nil
	end

	return result
end

return TurnClips
