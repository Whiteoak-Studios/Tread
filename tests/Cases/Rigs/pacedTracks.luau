--[[
    Given the step's settings, a gait track plays at the pool's speed times
    the body's speed over the stance speed the step picks for its state, the
    horizontal speed on the ground and the 3D speed in a swim or a climb,
    while every other track keeps the pool's speed, and the pool hands each
    pose its world's step settings
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out implementProperty and implementMethod

local Environment = require("../../Environment")

local ANIMATE: string = "src/Client/Rigs/Animate.luau"
local ANIMATE_PATH: string = "ReplicatedStorage.Packages.Tread.Client.Rigs.Animate" -- Where the pool requires it
local RIGS: string = "src/Client/Rigs/init.luau"
local RIG: string = "tests/Fixtures/Rigs/Rig.luau"
local STATE: string = "src/Step/State.luau"

local FULL: boolean = true
local SLOW: number = 0.5 -- The pool's speed, so a pace shows as a share of it
local SLOT: number = 4
local DISTANCE: number = 10

-- The step's stance speeds, studs/s, each a power of 2 so every pace below is exact
local STEP: { [string]: number } = {
	walk = 8,
	sprint = 16,
	crouch = 8,
	swim = 8,
	swimSprint = 16,
	ladder = 8,
	ladderSprint = 16,
}

-- One state and the speed its track plays at: the pool's times the pace the design's rules give
type Trial = {
	name: string,
	track: string,
	mode: string,
	posture: string,
	sprint: boolean,
	velocity: vector,
	speed: number,
}

local TRIALS: { Trial } = {
	{
		name = "a walk at half its speed, rising as it goes",
		track = "walk",
		mode = "Ground",
		posture = "Stand",
		sprint = false,
		velocity = vector.create(0, 3, -4),
		speed = SLOW * 4 / 8,
	},
	{
		name = "a sprint at three quarters of its speed",
		track = "sprint",
		mode = "Ground",
		posture = "Stand",
		sprint = true,
		velocity = vector.create(12, 0, 0),
		speed = SLOW * 12 / 16,
	},
	{
		name = "a crouched walk at a quarter of the crouch speed",
		track = "crouchWalk",
		mode = "Ground",
		posture = "Crouch",
		sprint = false,
		velocity = vector.create(0, 0, 2),
		speed = SLOW * 2 / 8,
	},
	{
		name = "a downed crawl, paced on the crouch speed the step moves it at",
		track = "crawl",
		mode = "Ground",
		posture = "Downed",
		sprint = false,
		velocity = vector.create(1, 0, 0),
		speed = SLOW * 1 / 8,
	},
	{
		name = "a swim, paced on its 3D speed",
		track = "swim",
		mode = "Swim",
		posture = "Stand",
		sprint = false,
		velocity = vector.create(3, 4, 0),
		speed = SLOW * 5 / 8,
	},
	{
		name = "a sprinting swim, paced on swimSprint",
		track = "swim",
		mode = "Swim",
		posture = "Stand",
		sprint = true,
		velocity = vector.create(0, 0, 4),
		speed = SLOW * 4 / 16,
	},
	{
		name = "a climb, paced on its 3D speed",
		track = "climb",
		mode = "Ladder",
		posture = "Stand",
		sprint = false,
		velocity = vector.create(0, 4, 0),
		speed = SLOW * 4 / 8,
	},
	{
		name = "a sprinting climb, paced on ladderSprint",
		track = "climb",
		mode = "Ladder",
		posture = "Stand",
		sprint = true,
		velocity = vector.create(0, 4, 0),
		speed = SLOW * 4 / 16,
	},
	{
		name = "a jump, which keeps the pool's speed",
		track = "jump",
		mode = "Air",
		posture = "Stand",
		sprint = false,
		velocity = vector.create(4, 6, 0),
		speed = SLOW,
	},
	{
		name = "an idle, which keeps the pool's speed",
		track = "idle",
		mode = "Ground",
		posture = "Stand",
		sprint = false,
		velocity = vector.zero,
		speed = SLOW,
	},
}

-- A stand-in AnimationTrack whose speed Play starts at its own and AdjustSpeed sets
local function track(): any
	local fake: any = { IsPlaying = false, speed = 1 }

	fake.Play = function (self: any)
		self.IsPlaying = true
		self.speed = 1
	end

	fake.Stop = function (self: any, _: number?)
		self.IsPlaying = false
	end

	fake.AdjustSpeed = function (self: any, speed: number)
		self.speed = speed
	end

	return fake
end

return function (): (boolean, string | nil)
	-- 1) Animate: each trial's track plays at the pool's speed times its pace
	local Animate = Environment.load(ANIMATE)
	local State = Environment.load(STATE)

	local tracks: { [string]: any } = {}
	for _, name: string in { "idle", "walk", "sprint", "crouchWalk", "crawl", "swim", "climb", "jump", "land" } do
		tracks[name] = track()
	end

	local animated: any = {
		tracks = tracks,
		playing = nil,
		speed = 1,
		pace = 1,
		rate = 1,
		still = false,
		land = tracks.land,
		lands = nil,
	}

	for _, trial: Trial in TRIALS do
		local state = State.new()
		state.mode = trial.mode
		state.posture = trial.posture
		state.sprint = trial.sprint
		state.velocity = trial.velocity

		Animate.pose(animated, state, FULL, SLOW, STEP)
		local played: any = tracks[trial.track]
		if animated.playing ~= played then
			return false, `{trial.name} played another track than {trial.track}`
		elseif played.speed ~= trial.speed then
			return false, `{trial.name} played at {played.speed}, not {trial.speed}`
		end
	end

	-- With no step settings a gait keeps the pool's speed
	local walking = State.new()
	walking.mode = "Ground"
	walking.velocity = vector.create(4, 0, 0)
	Animate.pose(animated, walking, FULL, SLOW)
	if tracks.walk.speed ~= SLOW then
		return false, `A walk posed with no step settings played at {tracks.walk.speed}, not {SLOW}`
	end

	-- 2) The pool hands each pose its world's step settings, and none without a world. Lune's RunService has no
	-- PreSimulation and its Workspace no BulkMoveTo, which a drawn rig needs, and Lune takes one registration of each a
	-- run, so a case that ran first may have made it
	pcall(roblox.implementProperty, "RunService", "PreSimulation", function (_: any): any
		return {
			Connect = function (_: any, _: () -> ()): any
				return { Disconnect = function (_: any) end }
			end,
		}
	end)
	pcall(roblox.implementMethod, "Workspace", "BulkMoveTo", function (_: any, parts: { any }, cframes: { any }, _: any)
		for index: number, part: any in parts do
			part.CFrame = cframes[index]
		end
	end)

	local handed: { any } = {}
	local function nothing() end
	local Stub: { [string]: any } = {
		check = nothing,
		places = function (_: any, _: any): { any }
			return {}
		end,
		load = function (_: Model, _: any, _: any, _: any, _: any): any
			return { tracks = {} }
		end,
		detail = nothing,
		pose = function (_: any, _: any, _: boolean, _: number?, step: any)
			table.insert(handed, step or false)
		end,
		speed = nothing,
		aim = nothing,
		plant = nothing,
		layer = nothing,
		stop = nothing,
		watch = nothing,
		markers = function (_: any): { string }
			return {}
		end,
		release = nothing,
	}

	local Rigs = Environment.load(RIGS, { [ANIMATE_PATH] = Stub })
	local Rig = Environment.load(RIG)

	local world: any = { collision = Rig.collision(), settings = STEP }
	local worlded = Rigs.new(Rig.settings({}), Rig.drawDistance, Rig.collision(), world)
	worlded:checkout(SLOT, {})
	worlded:pose(SLOT, walking, DISTANCE, 0)
	worlded:destroy()

	local bare = Rigs.new(Rig.settings({}), Rig.drawDistance, Rig.collision())
	bare:checkout(SLOT, {})
	bare:pose(SLOT, walking, DISTANCE, 0)
	bare:destroy()

	if handed[1] ~= STEP then
		return false, "A pool given a world handed its pose other step settings than the world's"
	elseif handed[2] ~= false then
		return false, `A pool given no world handed its pose {handed[2]} as the step settings`
	end

	return true, nil
end
