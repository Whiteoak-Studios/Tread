--[[
    HitTilt's DevRig check: its Waist turned by the lean and the pitch as
    Tread's layer turns it, its head read in its root's space before and
    after, against Shapes.place on a one-point shape at the head's rest point
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Engine = require(Packages.Tread.Step.Engine)
local Shapes = require(Packages.Tread.Step.Shapes)

local Held = require(ServerScriptService.Server.Functions.Held)
local Types = require(ServerScriptService.Server.Scenarios.Staff.Config.Types.Testbed)
local WaitFor = require(ServerScriptService.Server.Functions.WaitFor)

local CENTER: Vector3 = require(ServerScriptService.Server.Config.HitTilt).center
local RIG_AT: Vector3 = require(ServerScriptService.Server.Config.HitTilt).rig
local PITCH: number = require(ServerScriptService.Server.Config.HitTilt).pitch
local GAP: number = require(ServerScriptService.Server.Config.HitTilt).gap
local MOVED: number = require(ServerScriptService.Server.Config.HitTilt).moved
local BEATS: number = require(ServerScriptService.Server.Config.HitTilt).waits.beats
local TURN: number = require(ServerScriptService.Server.Config.HitTilt).waits.turn
local TEMPLATE: string = "DevRig" -- The dev place's R15 model in ReplicatedStorage, which the dev client draws every rig from
local HEAD_PART: string = "Head"
local WAIST_JOINT: string = "Waist" -- The DevRig's AnimationConstraint for the waist, named for its joint
local RIG_FOLDER: string = "HitTiltRig" -- The Workspace folder the DevRig's clone stands in
local AHEAD: number = 0 -- A yaw that faces -Z, as the NPC is built facing and the DevRig stands

-- The configured number of Heartbeats, one after another, each on its own deadline
local function beats(testbed: Types.Testbed, problems: { string }): boolean
	for _ = 1, BEATS do
		if not Held(testbed:heartbeat(), problems) then
			return false
		end
	end

	return true
end

-- The DevRig's clone readied as the client's rig pool readies it, with no Animator, since nothing plays on it
local function prepare(template: Model): (Model, BasePart?)
	local made: Model = template:Clone()
	local root: BasePart? = made.PrimaryPart

	for _, item: Instance in made:GetDescendants() do
		if
			item:IsA("Humanoid")
			or item:IsA("BaseScript")
			or item:IsA("BallSocketConstraint")
			or item:IsA("NoCollisionConstraint")
			or item:IsA("Animator")
		then
			item:Destroy()
		elseif item:IsA("BasePart") then
			item.Anchored = item == root
			item.CanCollide = false
			item.CanQuery = false
			item.CanTouch = false
		end
	end

	return made, root
end

return function (testbed: Types.Testbed, shared: Tread.Shared, lean: number, problems: { string }, figures: { string })
	local template: Instance? = ReplicatedStorage:FindFirstChild(TEMPLATE)
	if not template or not template:IsA("Model") then
		table.insert(problems, `ReplicatedStorage.{TEMPLATE} is missing or no Model`)

		return
	end

	local folder: Folder = Instance.new("Folder")
	folder.Name = RIG_FOLDER
	testbed:own(function ()
		folder:Destroy()
	end)

	local model: Model, root: BasePart? = prepare(template)
	model.Parent = folder
	if not root then
		table.insert(problems, `ReplicatedStorage.{TEMPLATE} has no PrimaryPart to anchor`)

		return
	end

	local head: Instance? = model:FindFirstChild(HEAD_PART)
	local joint: Instance? = model:FindFirstChild(WAIST_JOINT, true)
	if not head or not head:IsA("BasePart") or not joint or not joint:IsA("AnimationConstraint") then
		table.insert(problems, `the {TEMPLATE} has no {HEAD_PART} part or no {WAIST_JOINT} AnimationConstraint`)

		return
	end

	local attachment: Attachment? = joint.Attachment0
	if not attachment then
		table.insert(problems, `the {TEMPLATE}'s {WAIST_JOINT} has no Attachment0`)

		return
	end

	model:PivotTo(CFrame.new(CENTER + RIG_AT))
	folder.Parent = Workspace

	if not beats(testbed, problems) then
		return
	end

	-- Own space has the feet at the rig's lowest point, under its root and turned with it
	local box: CFrame, size: Vector3 = model:GetBoundingBox()
	local bottom: number = root.CFrame:PointToObjectSpace(box.Position).Y - size.Y / 2
	local feet: Vector3 = Vector3.new(0, bottom, 0)
	local pivot: number = root.CFrame:PointToObjectSpace(attachment.WorldPosition).Y - bottom

	-- Where the head stands in own space now
	local function headAt(): Vector3
		return root.CFrame:PointToObjectSpace(head.Position) - feet
	end

	local rest: Vector3 = headAt()
	local waist: number = shared.hitShapes.Stand.waist
	local point: Tread.Shape = { from = rest, to = rest, radius = 0 }
	local from: Shapes.Shapes = Shapes.cross({ body = point, zones = {}, waist = waist }, shared.hitShapes.bend)
	local into: Shapes.Shapes = Shapes.cross({ body = point, zones = {}, waist = waist })

	-- The layer holds the pitch to the bend, as Shapes.place does
	joint.Transform = CFrame.Angles(math.min(PITCH, from.bend), 0, -math.rad(lean))

	-- The engine may turn the head a Heartbeat later than the next, so it is read once it has left its rest point
	local moved: boolean = WaitFor(TURN, function (): boolean
		return (headAt() - rest).Magnitude > MOVED
	end)

	if not moved then
		table.insert(problems, `waited {TURN} s for the {TEMPLATE}'s head to turn with its {WAIST_JOINT}`)

		return
	end

	local turned: Vector3 = headAt()
	Shapes.place(from, into, vector.zero, AHEAD, lean, PITCH)

	local gap: number = (turned - Engine.toVector3(into.body.from)).Magnitude
	if gap > GAP then
		table.insert(problems, `the DevRig's turned head sat {gap} studs from Shapes.place's, past {GAP}`)
	end

	table.insert(
		figures,
		string.format(
			"the DevRig's Waist pivot stands %.3f studs above its lowest point, the table's %.3f",
			pivot,
			waist
		)
	)
	table.insert(figures, string.format("its turned head sat %.3f studs from Shapes.place's", gap))
end
