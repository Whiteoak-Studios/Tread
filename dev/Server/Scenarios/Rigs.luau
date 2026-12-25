--[[
    Poses the rig fixture's pool over a floor and a step it builds under
    Workspace.SpikeFixtures, with clips it registers itself: placing, tracks,
    the layer, planted feet, markers, the draw distance and the ragdoll
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Engine = require(ReplicatedStorage.Packages.Tread.Step.Engine)
local Rig = require(ServerScriptService.Fixtures.Rigs.Rig)
local Rigs = require(ReplicatedStorage.Packages.Tread.Client.Rigs)
local RigsTypes = require(ReplicatedStorage.Packages.Tread.Client.Config.Types.Rigs)
local State = require(ReplicatedStorage.Packages.Tread.Step.State)

local Anchored = require(ServerScriptService.Server.Functions.Anchored)
local RigReadings = require(ServerScriptService.Server.RigReadings)

local FIXTURE_HEIGHT: number = require(ServerScriptService.Server.Config.Rigs).height
local FLOOR_SIZE: Vector3 = require(ServerScriptService.Server.Config.Rigs).floor
local STEP_SIZE: Vector3 = require(ServerScriptService.Server.Config.Rigs).step
local STEP_CENTER_X: number = require(ServerScriptService.Server.Config.Rigs).stepX
local A_X: number = require(ServerScriptService.Server.Config.Rigs).aX
local B_X: number = require(ServerScriptService.Server.Config.Rigs).bX
local NEAR: number = require(ServerScriptService.Server.Config.Rigs).near
local PAST: number = require(ServerScriptService.Server.Config.Rigs).past
local PITCH: number = require(ServerScriptService.Server.Config.Rigs).pitch
local LEVEL: number = require(ServerScriptService.Server.Config.Rigs).level
local LEAN: number = require(ServerScriptService.Server.Config.Rigs).lean
local AHEAD: number = require(ServerScriptService.Server.Config.Rigs).ahead
local TURNED: number = require(ServerScriptService.Server.Config.Rigs).turned
local WALK_SPEED: number = require(ServerScriptService.Server.Config.Rigs).walkSpeed
local SWING: number = require(ServerScriptService.Server.Config.Rigs).swing
local STILL: number = require(ServerScriptService.Server.Config.Rigs).still
local MARKER: string = require(ServerScriptService.Server.Config.Rigs).marker.name
local MARKER_VALUE: string = require(ServerScriptService.Server.Config.Rigs).marker.value
local STATES: { string } = require(ServerScriptService.Server.Config.Rigs).states
local WALKING: { [string]: boolean } = require(ServerScriptService.Server.Config.Rigs).walking
local SETTLE_SECONDS: number = require(ServerScriptService.Server.Config.Rigs).settle
local READINGS: number = require(ServerScriptService.Server.Config.Rigs).readings
local READ_EVERY: number = require(ServerScriptService.Server.Config.Rigs).readEvery
local MARKER_SECONDS: number = require(ServerScriptService.Server.Config.Rigs).markerSeconds
local RAGDOLL_MARGIN: number = require(ServerScriptService.Server.Config.Rigs).ragdollMargin
local ANGLE_TOLERANCE: number = require(ServerScriptService.Server.Config.Rigs).angleTolerance
local FOOT_TOLERANCE: number = require(ServerScriptService.Server.Config.Rigs).footTolerance
local PLACE_TOLERANCE: number = require(ServerScriptService.Server.Config.Rigs).placeTolerance
local PUSHED: number = require(ServerScriptService.Server.Config.Rigs).pushed
local FELL: number = require(ServerScriptService.Server.Config.Rigs).fell
local LISTED: string = require(ServerScriptService.Server.Config.Rigs).listed
local SEPARATOR: string = "; " -- Between the problems in one report

-- Each rig's slot in the pool, and the body's slot rig A is re-keyed to when it dies
local A_SLOT: number = 0
local B_SLOT: number = 1
local BODY_SLOT: number = 2

type Call = Rig.Call
type Collision = State.Collision
type Pool = RigsTypes.Rigs
type State = State.State

-- What the run made that the scenario removes on every path
type Made = {
	collision: Collision?,
	rigs: Pool?,
	disconnect: (() -> ())?,
	measuring: RBXScriptConnection?,
}

--[[
    A state standing grounded on the floor at a place along X, with a
    facing
--]]

local function standing(x: number, facing: number): State
	local state: State = State.new()
	state.position = vector.create(x, FIXTURE_HEIGHT, 0)
	state.facing = facing
	state.mode = "Ground"
	state.grounded = true

	return state
end

--[[
    Poses rig A and rig B every frame, each frame ended so their roots
    move, until the deadline, or until done says so
--]]

local function poseFor(rigs: Pool, a: State, b: State, seconds: number, done: (() -> boolean)?)
	local deadline: number = os.clock() + seconds
	while os.clock() < deadline do
		rigs:pose(A_SLOT, a, NEAR, PITCH)
		rigs:pose(B_SLOT, b, NEAR, LEVEL)
		rigs:frame()

		if done and done() then
			return
		end

		RunService.Heartbeat:Wait()
	end
end

--[[
    Builds the floor and the step, registers the clips and runs the pool's
    two rigs through each check, adding a problem for each that fails: the
    still rigs' layer, places, tracks and feet, the walk's marker, the draw
    distance, the ragdoll and the releases
--]]

local function run(problems: { string }, folder: Folder, made: Made)
	-- Both collide and are queried, so the step's own casts and the planted feet meet them
	local canCollide: boolean = true
	local canQuery: boolean = true
	local floorAt: CFrame = CFrame.new(Vector3.new(0, FIXTURE_HEIGHT - FLOOR_SIZE.Y / 2, 0))
	local stepAt: CFrame = CFrame.new(Vector3.new(STEP_CENTER_X, FIXTURE_HEIGHT + STEP_SIZE.Y / 2, 0))
	Anchored("Floor", FLOOR_SIZE, floorAt, canCollide, canQuery, folder)
	Anchored("Step", STEP_SIZE, stepAt, canCollide, canQuery, folder)

	local collision: Collision = Engine.collision({ folder })
	made.collision = collision

	local still: Animation = RigReadings.clip(STILL, nil)
	local walk: Animation = RigReadings.clip(SWING, MARKER)
	local animations: { [string]: Animation } = {}
	for _, state: string in STATES do
		animations[state] = WALKING[state] and walk or still
	end

	local calls: { Call } = {}
	local rigs: Pool = Rigs.new(Rig.settings(calls, animations), Rig.drawDistance, collision)
	made.rigs = rigs

	local heard: { string } = {}
	made.disconnect = rigs:onMarker(function (slot: number, marker: string, value: string)
		table.insert(heard, `{slot} {marker} {value}`)
	end)

	-- 1) Two still rigs: A aiming up and leaning with its left foot over the step, B turned on the flat
	local a: Model = rigs:checkout(A_SLOT, {})
	local b: Model = rigs:checkout(B_SLOT, {})
	local stateA: State = standing(A_X, AHEAD)
	stateA.lean = LEAN
	local stateB: State = standing(B_X, TURNED)

	local turned: number? = nil
	local measuring: RBXScriptConnection = RunService.PostSimulation:Connect(function ()
		turned = RigReadings.degrees(RigReadings.waist(a), RigReadings.waist(b))
	end)
	made.measuring = measuring

	-- The foot where the first pose and its frame end leave it, before any step bends its leg
	rigs:pose(A_SLOT, stateA, NEAR, PITCH)
	rigs:pose(B_SLOT, stateB, NEAR, LEVEL)
	rigs:frame()
	local posed: number = os.clock()
	local before: number = RigReadings.footHeight(a)

	poseFor(rigs, stateA, stateB, SETTLE_SECONDS)
	measuring:Disconnect()

	local expected: number = RigReadings.degrees(CFrame.identity, CFrame.Angles(PITCH, 0, -math.rad(LEAN)))
	if turned == nil or math.abs(turned - expected) > ANGLE_TOLERANCE then
		table.insert(problems, `rig A's waist turned {turned} deg past rig B's, where the layer turns {expected}`)
	end

	local rootHeight: number = (Rig.template().PrimaryPart :: BasePart).Position.Y
	local placed: Vector3 = (a.PrimaryPart :: BasePart).Position
	local wanted: Vector3 = Vector3.new(A_X, FIXTURE_HEIGHT + rootHeight, 0)
	if (placed - wanted).Magnitude > PLACE_TOLERANCE then
		table.insert(problems, `rig A's root sits at {placed}, not {wanted}`)
	end

	local looking: Vector3 = (b.PrimaryPart :: BasePart).CFrame.LookVector
	if (looking - Vector3.new(-1, 0, 0)).Magnitude > PLACE_TOLERANCE then
		table.insert(problems, `rig B, facing pi/2, looks along {looking}, not -X`)
	end

	if not RigReadings.plays(a, still) or not RigReadings.plays(b, still) then
		table.insert(problems, "a still rig does not play the idle state's clip")
	end

	local lift: number = (Rig.template():FindFirstChild("LeftFoot") :: BasePart).Position.Y
	local onStep: number = FIXTURE_HEIGHT + STEP_SIZE.Y + lift
	local onFloor: number = FIXTURE_HEIGHT + lift
	if math.abs(RigReadings.footHeight(b) - onFloor) > FOOT_TOLERANCE then
		table.insert(problems, `rig B's left foot stands at {RigReadings.footHeight(b)}, not on the floor at {onFloor}`)
	end

	-- Rig A's planted foot must hold on the step, so it is read at moments across the span while both stay posed
	local readings: { string } = {}
	local off: boolean = false
	local holding: number = os.clock()
	poseFor(rigs, stateA, stateB, READ_EVERY * READINGS, function (): boolean
		local now: number = os.clock()
		if now - holding < READ_EVERY * #readings then
			return false
		end

		local height: number = RigReadings.footHeight(a)
		table.insert(readings, `{RigReadings.round(height)} at {RigReadings.round(now - posed)} s`)
		if math.abs(height - onStep) > FOOT_TOLERANCE then
			off = true
		end

		return #readings >= READINGS
	end)

	local heights: string = table.concat(readings, LISTED)
	print(`Rigs: rig A's left foot against the step at {RigReadings.round(onStep)}: {heights}`)
	if off or #readings < READINGS then
		local seen: string = RigReadings.planting(a, collision, before)
		local read: string = `{#readings} of {READINGS} readings`
		table.insert(
			problems,
			`rig A's left foot did not hold on the step at {RigReadings.round(onStep)} in {read}: {heights}; {seen}`
		)
	end

	-- 2) Rig A walks in place until its walk clip's marker reaches the callback
	stateA.velocity = vector.create(0, 0, -WALK_SPEED)
	stateA.lean = 0
	poseFor(rigs, stateA, stateB, MARKER_SECONDS, function (): boolean
		return #heard > 0
	end)

	if not RigReadings.plays(a, walk) then
		table.insert(problems, "a walking rig does not play the walk state's clip")
	end

	local wantedMarker: string = `0 {MARKER} {MARKER_VALUE}`
	if heard[1] ~= wantedMarker then
		local reason: string = `rig A's walk raised {heard[1] or "no marker"} within {MARKER_SECONDS} s`
		table.insert(problems, `{reason}, not {wantedMarker}; a warning above names an unread clip`)
	end

	-- 3) Past the draw distance the rig leaves Workspace, and back inside it returns
	rigs:pose(A_SLOT, stateA, Rig.drawDistance + PAST, LEVEL)
	if a.Parent ~= nil then
		table.insert(problems, "rig A stayed in Workspace past the draw distance")
	end
	rigs:pose(A_SLOT, stateA, NEAR, LEVEL)
	rigs:frame()
	if a.Parent == nil then
		table.insert(problems, "rig A did not come back inside the draw distance")
	end

	-- 4) Rig A dies, re-keyed to slot 2, pushed along -Z, and freezes where it settles
	local torso = a:FindFirstChild("UpperTorso") :: BasePart
	local died: Vector3 = torso.Position
	rigs:ragdoll(A_SLOT, BODY_SLOT, vector.create(0, 0, -1))

	local deadline: number = os.clock() + Rig.bodies.maxSeconds + RAGDOLL_MARGIN
	while not RigReadings.frozen(a) and os.clock() < deadline do
		rigs:pose(B_SLOT, stateB, NEAR, LEVEL)
		rigs:frame()
		RunService.Heartbeat:Wait()
	end

	local travel: Vector3 = torso.Position - died
	if not RigReadings.frozen(a) then
		table.insert(
			problems,
			`rig A's ragdoll had not frozen {Rig.bodies.maxSeconds + RAGDOLL_MARGIN} s after its death`
		)
	elseif Vector3.new(travel.X, 0, travel.Z).Magnitude < PUSHED or -travel.Y < FELL then
		table.insert(problems, `rig A's torso moved {travel} from where it died, not pushed and fallen`)
	end

	-- 5) The body's release destroys its rig, and the other goes back to the pool
	table.clear(calls)
	rigs:release(BODY_SLOT)
	rigs:release(B_SLOT)
	if a.Parent ~= nil or #calls ~= 2 or calls[1].rig ~= a or calls[2].rig ~= b then
		table.insert(problems, "the releases did not undress both rigs once and take both out of Workspace")
	end

	local released: boolean = pcall(rigs.pose, rigs, BODY_SLOT, stateA, NEAR, LEVEL, nil)
	if released then
		table.insert(problems, "a pose of the released body's slot was taken")
	end
end

return function (): (boolean, string | nil)
	local problems: { string } = {}

	local root: Instance? = Workspace:FindFirstChild("SpikeFixtures")
	local madeRoot: boolean = root == nil
	if not root then
		local fixtures: Folder = Instance.new("Folder")
		fixtures.Name = "SpikeFixtures"
		fixtures.Parent = Workspace
		root = fixtures
	end

	local folder: Folder = Instance.new("Folder")
	folder.Name = "Rigs"
	folder.Parent = root

	local made: Made = {}
	local ran: boolean, failure: any = pcall(run, problems, folder, made)
	if not ran then
		table.insert(problems, `the scenario threw: {failure}`)
	end

	-- Everything it made goes, whatever the run did
	local measuring: RBXScriptConnection? = made.measuring
	if measuring then
		measuring:Disconnect()
	end

	local disconnect: (() -> ())? = made.disconnect
	if disconnect then
		disconnect()
	end

	local rigs: Pool? = made.rigs
	if rigs then
		rigs:destroy()
	end

	local collision: Collision? = made.collision
	if collision then
		collision.destroy()
	end

	folder:Destroy()
	if madeRoot and root and #root:GetChildren() == 0 then
		root:Destroy()
	end

	if Workspace:FindFirstChild("TreadRigs") then
		table.insert(problems, "the pool's folder was left in Workspace")
	end

	if #problems > 0 then
		return false, table.concat(problems, SEPARATOR)
	end

	return true, nil
end
