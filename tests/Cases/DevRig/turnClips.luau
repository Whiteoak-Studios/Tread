--[[
    Checks the Studio turn pair at registration and through Tread's client
    settings. Each turn plants one foot while the other steps around
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Environment = require("../../Environment")
local Kit = require("../../Fixtures/Exploits/Kit")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local CLIPS: string = "dev/Client/TurnClips.luau"
local HALF_WIDTH: number = 0.5 -- Hip offset from center, in studs on the R15 fixture
local BONE: number = 1.2 -- Length of each upper and lower leg on the fixture
local LENGTH: number = 0.4
local ANGLE: number = math.rad(45)
local CLOSE: number = 4 / 65536 -- Lune rounds three Pose rotations to increments of 1/65536
local LIFT: number = 0.1 -- Minimum ankle clearance at the top of a step, in studs
local DRIFT: number = 0.015 -- The planted ankle may rise slightly at full extension

-- Apply the three keyed rotations to the fixture's leg while the root turns
local function checkLeg(hips: any, body: any, direction: number, side: number, t: number): number
	local name: string = side == 1 and "Left" or "Right"
	local thigh: any = hips[`{name}UpperLeg`]
	local shin: any = thigh[`{name}LowerLeg`]
	local foot: any = shin[`{name}Foot`]
	for _, part: any in { thigh, shin, foot } do
		assert(part.Weight == 1 and part.CFrame.Position.Magnitude == 0, "A leg key lost weight or translated")
		if t == 0 or t == 1 then
			assert(part.CFrame == roblox.CFrame.identity, "Bent endpoint")
		end
	end

	local offset: any = roblox.CFrame.new(-side * HALF_WIDTH, 0, 0)
	local bone: any = roblox.CFrame.new(0, -BONE, 0)
	local ankle: any = body * offset * thigh.CFrame * bone * shin.CFrame * bone * foot.CFrame
	local first: boolean = side == direction
	if (first and t >= 0.5 - CLOSE) or (not first and t <= 0.5 + CLOSE) then
		local heading: any = roblox.CFrame.Angles(0, first and direction * ANGLE or 0, 0)
		local rest: any = heading * offset * bone * bone
		assert((ankle.Position - rest.Position).Magnitude < DRIFT, "A supporting ankle moved off its mark")
		assert((ankle.LookVector - rest.LookVector).Magnitude < CLOSE, "The supporting foot turned with the root")
		assert((ankle.UpVector - rest.UpVector).Magnitude < CLOSE, "The supporting sole tilted")
	end

	return ankle.Position.Y + 2 * BONE
end

local function checkClip(sequence: any, direction: number)
	assert(sequence:IsA("KeyframeSequence") and not sequence.Loop, "Expected a single turn")
	assert(sequence.Priority == roblox.Enum.AnimationPriority.Action, "Idle would compete with these leg keys")
	local firstLift: number, secondLift: number = 0, 0
	local start: boolean, finish: boolean = false, false
	for _, frame: any in sequence:GetChildren() do
		assert(frame:IsA("Keyframe") and #frame:GetDescendants() == 8, "Unexpected joint or marker")
		local root: any = frame.HumanoidRootPart
		local hips: any = root.LowerTorso
		for _, part: any in { root, hips } do
			assert(part.Weight == 0 and part.CFrame == roblox.CFrame.identity, "Clip keyed the root")
		end

		local t: number = math.clamp(frame.Time / LENGTH, 0, 1)
		assert(frame.Time >= 0 and frame.Time <= LENGTH + CLOSE, "Wrong clip duration")
		start = start or t == 0
		finish = finish or t == 1
		local body: any = roblox.CFrame.Angles(0, direction * ANGLE * t * t * (3 - 2 * t), 0)
		firstLift = math.max(firstLift, checkLeg(hips, body, direction, direction, t))
		secondLift = math.max(secondLift, checkLeg(hips, body, direction, -direction, t))
	end

	assert(start and finish and firstLift > LIFT and secondLift > LIFT, "Missing endpoints or a foot never lifted")
end

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local gameStub: any = globals.game
	local packages: any = gameStub:GetService("ReplicatedStorage").Packages
	local Config: any = globals.require(packages.Tread.Config)
	local Example: any = globals.require(gameStub:GetService("ServerScriptService").Fixtures.Config.Example)
	local clips: { [string]: any } = {}
	local registrations: number = 0
	local warnings: number = 0
	local fail: boolean = false
	local provider = {
		RegisterAnimationClip = function (_: any, clip: any): string
			registrations += 1
			if fail and registrations == 2 then
				error("Second registration failed")
			end

			local hash: string = `rbxhash://temporary{registrations}`
			clips[hash] = clip
			return hash
		end,
	}

	local services = {
		GetService = function (_: any, name: string): any
			return name == "AnimationClipProvider" and provider or gameStub:GetService(name)
		end,
	}

	local module: any = roblox.Instance.new("ModuleScript")
	local load = Kit.loader(services, { [module] = CLIPS }, {}, globals.require, {
		warn = function (_: string)
			warnings += 1
		end,
	})
	local TurnClips: any = load(module)
	assert(TurnClips.register(true) == nil and registrations == 0, "A live client tried to register Studio clips")
	Kit.studio(gameStub, true)
	assert(TurnClips.register(false) == nil and registrations == 0, "A disabled preview registered clips")
	fail = true
	assert(TurnClips.register(true) == nil and warnings == 1, "A failed second registration left half a pair")

	fail = false
	local settings: any = Example.client()
	settings.turnSteps = TurnClips.register(true)
	local pair: any = Config.client(Example.shared(), settings)
	assert(pair and pair.threshold == 8192 and pair.left ~= pair.right, "Studio pair did not configure 45-degree turns")
	checkClip(clips[pair.left], 1)
	checkClip(clips[pair.right], -1)
	return true, nil
end
