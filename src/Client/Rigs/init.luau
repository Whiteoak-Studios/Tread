--[[
    The client's rig pool: its readied clone of the game's rig template, the
    rigs built from it and their teardown, with every other concern's methods
    merged on from the files beside it
--]]

--!strict
local Rigs = {}
Rigs.__index = Rigs

local Workspace = game:GetService("Workspace")

local Animate = require(script.Animate)
local Config = require(script.Parent.Parent.Config)
local Deaths = require(script.Deaths)
local Draw = require(script.Draw)
local FirstPerson = require(script.FirstPerson)
local Gates = require(script.Gates)
local Pool = require(script.Pool)
local Ragdoll = require(script.Ragdoll)
local RigHost = require(script.RigHost)
local State = require(script.Parent.Parent.Step.State)
local Tracks = require(script.Tracks)
local TurnSteps = require(script.Parent.Parent.Config.TurnSteps)
local Types = require(script.Parent.Config.Types.Rigs)
local View = require(script.View)

local AUTHORED: number = 1 -- The track speed every rig starts at, each track's own
local UNCAPPED: PerFrame = {} -- The caps of a pool given none, under which every request starts at once
local EACH_FRAME: boolean = false -- A gate whose requests each pose asks again, as a switch's and a draw's are
local UNTIL_GRANTED: boolean = true -- A gate whose requests stand until the frame's end grants them, as a ragdoll's do
local DESCENDANTS: boolean = true -- A joint is found anywhere in the rig, not among the model's children alone
local FOLDER: string = "TreadRigs" -- The folder in Workspace the pool makes where the settings give no rigFolder

-- The 15 R15 joints mode A's adapter maps, each a logical name the game's joints map names an instance for
local JOINTS: { string } = {
	"Root",
	"Waist",
	"Neck",
	"LeftShoulder",
	"LeftElbow",
	"LeftWrist",
	"RightShoulder",
	"RightElbow",
	"RightWrist",
	"LeftHip",
	"LeftKnee",
	"LeftAnkle",
	"RightHip",
	"RightKnee",
	"RightAnkle",
}

type Animated = Animate.Animated
type Collision = State.Collision
type Entry = Types.Entry
type Fields = Types.Fields
type Joints = Types.Joints
type Marker = Types.Marker
type PerFrame = Config.PerFrame
type Place = Animate.Place
type Self = Types.Rigs
type Settings = Types.Settings
type World = State.World

-- The joint instance a rig holds for a logical joint, erroring naming what is missing
local function jointOf(rig: Model, names: Joints, logical: string): AnimationConstraint
	local name: string? = names[logical]
	if type(name) ~= "string" then
		error(`The joints map names no joint for {logical}`, 3)
	end

	local found: Instance? = rig:FindFirstChild(name, DESCENDANTS)
	if not found or not found:IsA("AnimationConstraint") then
		error(`The rig {rig.Name} has no AnimationConstraint named {name} for {logical}`, 3)
	end

	local attachment1: Attachment? = found.Attachment1
	if not found.Attachment0 or not attachment1 or not attachment1.Parent or not attachment1.Parent:IsA("BasePart") then
		error(`The rig {rig.Name}'s {name} joins no two parts by their attachments`, 3)
	end

	return found
end

-- The lowest point of any part of a model, each part's extent along the world's Y read from its axes
local function lowest(model: Model): number
	local bottom: number = math.huge
	for _, item: Instance in model:GetDescendants() do
		if item:IsA("BasePart") then
			local frame: CFrame = item.CFrame
			local size: Vector3 = item.Size
			local x: number = math.abs(frame.RightVector.Y) * size.X
			local y: number = math.abs(frame.UpVector.Y) * size.Y
			local z: number = math.abs(frame.LookVector.Y) * size.Z
			bottom = math.min(bottom, frame.Position.Y - (x + y + z) / 2)
		end
	end

	return bottom
end

--[[
    The pool's own clone of the game's template, readied as every rig needs
    it, with no original Humanoid, script, ball socket or no-collision
    pair. Only the root is anchored. The pool installs its own animation
    host, and no part collides, is queried or is touched.
--]]

local function prepare(given: Model, recycle: boolean): Model
	local template: Model = given:Clone()
	local root: BasePart? = template.PrimaryPart

	for _, item: Instance in template:GetDescendants() do
		if
			item:IsA("Humanoid")
			or item:IsA("BaseScript")
			or item:IsA("BallSocketConstraint")
			or item:IsA("NoCollisionConstraint")
		then
			item:Destroy()
		elseif item:IsA("BasePart") then
			item.Anchored = item == root
			item.CanCollide = false
			item.CanQuery = false
			item.CanTouch = false
		end
	end

	RigHost.install(template, recycle)

	return template
end

--[[
    A pool over its own readied clone of the game's rig template, any R15
    model, Roblox's own included, while the game's model is never changed.
    The clone is checked against what the pool needs from it: a PrimaryPart
    as its root, each R15 joint as an AnimationConstraint, legs whose knees
    can bend, an Animation for every state and the limits of every joint
    but Root. The caps of perFrame and the spare rigs of pool, each read
    once here, hold what its frame's end starts. Rigs draw in rigFolder,
    refused unless it is the Workspace or inside it, or with none in a
    folder the pool makes in Workspace

    @ drawDistance | this device class's character draw distance
    @ collision | the step's own casts, which feet are planted with
    @ world | the world whose casts feet are planted with in place of
    collision, read at each plant, since a platform wraps them later, and
    whose hit shapes' bend, read once here, holds every Waist's aim pitch
    @ pair | the validated startup snapshot, absent for a disabled boot
--]]

function Rigs.new(
	settings: Settings,
	drawDistance: number,
	collision: Collision,
	world: World?,
	pair: TurnSteps.Pair?
): Self
	local given: Model = settings.rig
	if typeof(given) ~= "Instance" or not given:IsA("Model") then
		error(`Rigs.new takes a Model as the rig template, not a {typeof(given)}`, 2)
	elseif not given.Archivable then
		error(`The rig template {given.Name} is not Archivable, so it can't be cloned`, 2)
	end

	-- A rig drawn outside the Workspace never renders
	local rigFolder: Instance? = settings.rigFolder
	if rigFolder ~= nil then
		local instance: boolean = typeof(rigFolder) == "Instance"
		if not instance or rigFolder ~= Workspace and not rigFolder:IsDescendantOf(Workspace) then
			local named: string = instance and rigFolder:GetFullName() or typeof(rigFolder)
			error(`The client settings' rigFolder must be the Workspace or inside it, not {named}`, 2)
		end
	end

	local pool: index<Settings, "pool"> = settings.pool
	local recycle: boolean = pool ~= nil and pool.recycleHidden == true
	local template: Model = prepare(given, recycle)
	local root: BasePart? = template.PrimaryPart
	if not root then
		error(`The rig template {template.Name} has no PrimaryPart, the root its rigs are placed by`, 2)
	end

	local joints: { [string]: AnimationConstraint } = {}
	for _, logical: string in JOINTS do
		joints[logical] = jointOf(template, settings.joints, logical)
	end

	Animate.check(settings.animations)
	Ragdoll.check(settings.bodies, JOINTS)

	if type(drawDistance) ~= "number" or not (drawDistance > 0) then
		error(`Rigs.new takes a draw distance above 0, not {drawDistance}`, 2)
	elseif type(collision) ~= "table" or type(collision.ray) ~= "function" then
		error("Rigs.new takes the step's Collision, whose ray plants the feet", 2)
	elseif world ~= nil and (type(world) ~= "table" or type(world.collision) ~= "table") then
		error(`Rigs.new takes the step's World, whose casts plant the feet, or none, not a {typeof(world)}`, 2)
	end

	-- How each leg bends and where its foot sits on the template, which every rig shares
	local places: { Place } = Animate.places(root, joints)
	local rootHeight: number = root.CFrame.Position.Y - lowest(template)
	local head: BasePart = (joints.Neck.Attachment1 :: Attachment).Parent :: BasePart

	local folder: Instance = rigFolder or Instance.new("Folder")
	if rigFolder == nil then
		folder.Name = FOLDER
		folder.Parent = Workspace
	end

	local perFrame: PerFrame = settings.perFrame or UNCAPPED
	local hitShapes: State.HitShapes? = world and world.hitShapes
	local bend: number? = hitShapes and hitShapes.bend

	local fields: Fields = {
		_settings = settings,
		_steps = pair,
		_template = template,
		_drawDistance = drawDistance,
		_collision = collision,
		_world = world,
		_bend = bend and math.rad(bend) or math.huge,
		_rootHeight = rootHeight,
		_headHeight = math.max(root.CFrame:PointToObjectSpace(head.CFrame.Position).Y, 0),
		_places = places,
		_folder = folder,
		_made = rigFolder == nil,
		_pool = {} :: { Entry },
		_slots = {} :: { [number]: Entry },
		_rigs = {} :: { Entry },
		_markers = {} :: { [string]: { string } },
		_reading = {} :: { [string]: boolean },
		_listeners = {} :: { [{ nil }]: Marker },
		_layering = nil :: RBXScriptConnection?,
		_queued = {} :: { Entry },
		_frozen = {} :: { Entry },
		_moved = {} :: { BasePart },
		_targets = {} :: { CFrame },
		_switches = Gates.new(perFrame.switches, EACH_FRAME),
		_draws = Gates.new(perFrame.draws, EACH_FRAME),
		_ragdolls = Gates.new(perFrame.ragdolls, UNTIL_GRANTED),
		_spare = pool and pool.spare,
		_recycleHidden = recycle,
		_builds = perFrame.builds,
		_own = nil :: number?,
		_copy = nil :: Entry?,
		_watched = nil :: number?,
		_speed = AUTHORED,
		_eased = nil :: number?,
		_easedAt = 0,
		_firstPerson = FirstPerson.new(),
		_container = nil :: Model?,
		_destroyed = false,
	}

	return setmetatable(fields, Rigs) :: any
end

--[[
    A new rig cloned from the pool's readied template, its joint instances
    found by their logical names, out of Workspace and in no slot
--]]

function Rigs._build(self: Self): Entry
	local settings: Settings = self._settings
	local rig: Model = self._template:Clone()

	local joints: { [string]: AnimationConstraint } = {}
	for _, logical: string in JOINTS do
		joints[logical] = jointOf(rig, settings.joints, logical)
	end

	local root: BasePart = rig.PrimaryPart :: BasePart
	local entry: Entry = {
		rig = rig,
		root = root,
		joints = joints,
		slot = nil,
		holding = false,
		drawn = false,
		outlined = false,
		placed = nil,
		facing = 0,
		target = root.CFrame,
		raised = nil,
		lifts = false,
		lying = false,
		queued = false,
		distance = math.huge,
		state = nil,
		pitch = 0,
		back = 0,
		heading = 0,
		full = false,
		admitted = false,
		dying = false,
		frozen = false,
		push = nil,
		animated = nil,
		body = nil,
		kicks = {},
		headYaw = 0,
		headPitch = 0,
	}
	table.insert(self._rigs, entry)

	return entry
end

--[[
    Sets the draw distance in studs, past which a rig's next pose takes it
    out of Workspace, as the client's render distance changes
--]]

function Rigs.setDrawDistance(self: Self, distance: number)
	if type(distance) ~= "number" or not (distance > 0) then
		error(`Rigs.setDrawDistance takes a draw distance above 0, not {distance}`, 2)
	end

	self._drawDistance = distance
end

--[[
    Destroys every rig, pooled, drawn or lying, disconnects the layer and
    every marker callback, and cancels each ragdoll's next check. A
    rigFolder the game gave stays, and a folder the pool made goes
--]]

function Rigs.destroy(self: Self)
	self._destroyed = true
	self._firstPerson:release() -- Its head shadow may be waiting outside the rig

	local layering: RBXScriptConnection? = self._layering
	if layering then
		layering:Disconnect()
		self._layering = nil
	end

	for _, entry: Entry in self._rigs do
		local body: Ragdoll.Body? = entry.body
		if body then
			Ragdoll.stop(body)
		end

		local animated: Animated? = entry.animated
		if animated then
			Animate.release(animated)
		end

		entry.rig:Destroy()
	end

	table.clear(self._rigs)
	table.clear(self._pool)
	table.clear(self._slots)
	table.clear(self._frozen)
	table.clear(self._listeners)
	self._own = nil
	self._copy = nil
	self._template:Destroy()

	-- The outlined rigs' model is the pool's own even inside a folder the game gave, which stays
	local container: Model? = self._container
	if container then
		container:Destroy()
		self._container = nil
	end

	if self._made then
		self._folder:Destroy()
	end
end

local _: Types.Own, _: Types.Pool, _: Types.Draw, _: Types.Tracks, _: Types.Deaths, _: Types.View =
	Rigs, Pool, Draw, Tracks, Deaths, View
local _: typeof(Pool), _: typeof(Draw), _: typeof(Tracks), _: typeof(Deaths), _: typeof(View) =
	{} :: Types.Pool, {} :: Types.Draw, {} :: Types.Tracks, {} :: Types.Deaths, {} :: Types.View

-- Each concern's methods are defined in one file beside this one, and a name defined twice is a bug
local parts: { any } = { Pool, Draw, Tracks, Deaths, View }

for _, part in parts do
	for name: string, method in part do
		assert(Rigs[name] == nil, `Rigs.{name} is defined twice`)
		Rigs[name] = method
	end
end

return Rigs
