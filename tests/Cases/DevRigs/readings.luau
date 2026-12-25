--[[
    RigReadings loads in the dev harness and reads known poses as the Rigs
    scenario reads them: the turn between CFrames, the waist, the left foot,
    the tracks, a frozen ragdoll, the planting report, and its clips
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local DevServer = require("../../Fixtures/DevServer/Harness")
local Environment = require("../../Environment")
local Kit = require("../../Fixtures/Exploits/Kit")

local RIG_READINGS: string = "dev/Server/RigReadings.luau"
local RIG: string = "tests/Fixtures/Rigs/Rig.luau"
local CLOSE: number = 1e-4 -- Degrees or studs a CFrame's single-precision parts may leave
local TILT: number = 0.4 -- Radians the waist and the hip turn about X
local TILT_DEGREES: number = 22.918311805232928
local LEAN: number = 12 -- Degrees the scenario's rig A leans by
local LAYER_DEGREES: number = 25.718940952004573 -- Its layer, the tilt and the lean, as the old file read it
local KNEE: number = -12 -- Degrees the knee turns about Z
local WAIST_REST: any = roblox.Vector3.new(0, 1, 0) -- The upper torso's center above the lower's at rest
local WAIST_PIVOT: any = roblox.CFrame.new(0, 0.2, 0) -- From the lower torso's center to the waist
local UPPER_REST: any = roblox.CFrame.new(0, 0.8, 0) -- From the waist to the upper torso's center
local TURNED_WAIST: any = roblox.Vector3.new(0, 0.9368487952, 0.3115346738) -- 0.2 + 0.8 cos 0.4, 0.8 sin 0.4
local ROOT: any = roblox.CFrame.new(-10, 1013, 0) * roblox.CFrame.Angles(0, math.pi / 2, 0) -- Rig A's root, turned
local FOOT: any = roblox.Vector3.new(-10, 1010.65, 0.5)
local ORIGIN: any = roblox.Vector3.new(-10, 1013, 0.5) -- Above the foot at the floor's top plus the root's height
local DOWN: number = -6 -- Twice the root's height
local STEP_TOP: number = 1011
local BEFORE: number = 1011.15
local TRACK_ID: string = "rbxassetid://7"
local CLIP_ID: string = "rbxassetid://9"
local SWING: number = 0.5
local SIN: number = 0.479425538604203 -- sin 0.5
local COS: number = 0.8775825618903728 -- cos 0.5
local MARKER: string = "Step"
local MARKER_VALUE: string = "left"
local TIMES: { number } = { 0, 0.5, 1 } -- Each keyframe's, over a clip a second long
local DIRECTIONS: { number } = { 1, -1, 1 } -- Which way each keyframe swings the left thigh

-- Each number round writes, and what it should write
local ROUNDED: { { value: number, text: string } } = {
	{ value = 1011.1500244140625, text = "1011.150" },
	{ value = -2.0004, text = "-2.000" },
	{ value = 0.25, text = "0.250" },
	{ value = 12.3456, text = "12.346" },
}

--[[
    A stand-in for what clip makes, writing down every child it is given
    and how
--]]

local function fake(className: string): any
	local made: { [string]: any } = { ClassName = className, added = {} }
	for _, method: string in { "AddSubPose", "AddPose", "AddMarker", "AddKeyframe" } do
		made[method] = function (self: any, child: any)
			table.insert(self.added, { method = method, child = child })
		end
	end

	return made
end

--[[
    A rig as the readings take it, its tracks those given, its parts the
    model's
--]]

local function withTracks(model: any, tracks: { any }): any
	local animator: any = {
		GetPlayingAnimationTracks = function (_: any): { any }
			return tracks
		end,
	}
	local controller: any = {
		FindFirstChildOfClass = function (_: any, className: string): any
			return className == "Animator" and animator or nil
		end,
	}

	return {
		PrimaryPart = model.PrimaryPart,

		FindFirstChild = function (_: any, name: string, recursive: boolean?): any
			return model:FindFirstChild(name, recursive)
		end,

		FindFirstChildOfClass = function (_: any, className: string): any
			return className == "AnimationController" and controller or nil
		end,
	}
end

--[[
    Whether a thigh's pose is named so and turned about X so its up vector
    reads y and z
--]]

local function swung(pose: any, name: string, z: number, y: number): boolean
	local up: any = pose.CFrame.YVector

	return pose.Name == name and math.abs(up.X) < CLOSE and math.abs(up.Y - y) < CLOSE and math.abs(up.Z - z) < CLOSE
end

return function (): (boolean, string | nil)
	local loaded: DevServer.Loaded = DevServer.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local fixtures: any = dataModel:GetService("ServerScriptService").Fixtures
	local Rig: any = Environment.load(RIG)

	-- The fixture's template with each part's Position read from its CFrame, which Lune's Part keeps apart
	local function template(): any
		local model: any = Rig.template()
		for _, item: any in model:GetDescendants() do
			if item:IsA("BasePart") then
				item.Position = item.CFrame.Position
			end
		end

		return model
	end

	local registered: { any } = {}
	local provider: any = {
		RegisterAnimationClip = function (_: any, sequence: any): string
			table.insert(registered, sequence)

			return CLIP_ID
		end,
	}

	local globals: { [string]: any } = {
		Instance = { new = fake },

		game = {
			GetService = function (_: any, name: string): any
				return name == "AnimationClipProvider" and provider or dataModel:GetService(name)
			end,
		},
	}

	local stands: { [any]: any } = { [fixtures.Rigs.Rig] = { template = template, joints = Rig.joints } }
	local files: { [any]: string } = { [server.RigReadings] = RIG_READINGS }
	local RigReadings: any = Kit.loader(dataModel, files, stands, loaded.require, globals)(server.RigReadings)

	-- 1) The turn between two CFrames: none, about one axis, half a turn, and the scenario's layer
	local turns: { { to: any, degrees: number } } = {
		{ to = roblox.CFrame.identity, degrees = 0 },
		{ to = roblox.CFrame.Angles(TILT, 0, 0), degrees = TILT_DEGREES },
		{ to = roblox.CFrame.Angles(0, math.pi, 0), degrees = 180 },
		{ to = roblox.CFrame.Angles(TILT, 0, -math.rad(LEAN)), degrees = LAYER_DEGREES },
	}

	for _, turn: { to: any, degrees: number } in turns do
		local read: number = RigReadings.degrees(roblox.CFrame.identity, turn.to)
		if not (math.abs(read - turn.degrees) < CLOSE) then
			return false, `degrees read {read} for a turn of {turn.degrees}`
		end
	end

	-- 2) The waist: the upper torso in the lower's space, the same with the whole rig turned, then turned about the waist
	local rig: any = template()
	local lower: any = rig:FindFirstChild("LowerTorso")
	local upper: any = rig:FindFirstChild("UpperTorso")
	local rest: any = RigReadings.waist(rig)
	if (rest.Position - WAIST_REST).Magnitude > CLOSE or RigReadings.degrees(roblox.CFrame.identity, rest) > CLOSE then
		return false, `The waist at rest read {rest}`
	end

	local facing: any = roblox.CFrame.Angles(0, math.pi / 2, 0)
	lower.CFrame = facing * lower.CFrame
	upper.CFrame = facing * upper.CFrame
	local faced: any = RigReadings.waist(rig)
	if (faced.Position - rest.Position).Magnitude > CLOSE or RigReadings.degrees(rest, faced) > CLOSE then
		return false, `The waist of a turned rig read {faced}, not {rest}`
	end

	upper.CFrame = lower.CFrame * WAIST_PIVOT * roblox.CFrame.Angles(TILT, 0, 0) * UPPER_REST
	local tilted: any = RigReadings.waist(rig)
	local tiltedBy: number = RigReadings.degrees(roblox.CFrame.identity, tilted)
	if (tilted.Position - TURNED_WAIST).Magnitude > CLOSE or math.abs(tiltedBy - TILT_DEGREES) > CLOSE then
		return false, `The waist turned {TILT} about X read {tilted}, {tiltedBy} degrees`
	end

	-- 3) The left foot's height, and numbers to three places
	local foot: any = rig:FindFirstChild("LeftFoot")
	foot.Position = FOOT
	if math.abs(RigReadings.footHeight(rig) - FOOT.Y) > CLOSE then
		return false, `footHeight read {RigReadings.footHeight(rig)}, not {FOOT.Y}`
	end

	for _, entry: { value: number, text: string } in ROUNDED do
		if RigReadings.round(entry.value) ~= entry.text then
			return false, `round wrote {entry.value} as {RigReadings.round(entry.value)}, not {entry.text}`
		end
	end

	-- 4) The tracks a rig plays
	local idle: any = { AnimationId = TRACK_ID }
	local walk: any = { AnimationId = CLIP_ID }
	local both: any =
		withTracks(rig, { { Animation = walk, WeightCurrent = 1 }, { Animation = idle, WeightCurrent = 0 } })
	if not RigReadings.plays(both, idle) or not RigReadings.plays(both, walk) then
		return false, "plays missed a track the rig plays"
	elseif RigReadings.plays(both, {}) or RigReadings.plays(withTracks(rig, {}), idle) then
		return false, "plays found a track the rig does not play"
	end

	-- 5) A ragdoll is frozen only once every part is anchored and no joint, socket or controller is left
	local body: any = template()
	if RigReadings.frozen(body) then
		return false, "A posed rig read as frozen"
	end

	for _, item: any in body:GetDescendants() do
		if item:IsA("BasePart") then
			item.Anchored = true
		end
	end

	if RigReadings.frozen(body) then
		return false, "A rig with its joints and controller read as frozen"
	end

	for _, item: any in body:GetDescendants() do
		if item:IsA("AnimationConstraint") or item:IsA("AnimationController") then
			item:Destroy()
		end
	end

	if not RigReadings.frozen(body) then
		return false, "An anchored rig with its machinery gone did not read as frozen"
	end

	local socket: any = roblox.Instance.new("BallSocketConstraint")
	socket.Parent = body:FindFirstChild("UpperTorso")
	if RigReadings.frozen(body) then
		return false, "A rig holding a BallSocketConstraint read as frozen"
	end

	socket:Destroy()
	body:FindFirstChild("LeftFoot").Anchored = false
	if RigReadings.frozen(body) then
		return false, "A rig with a part unanchored read as frozen"
	end

	-- 6) The planting report: the ray under the foot as the pool casts it, the leg's turns, the feet and the tracks
	rig.PrimaryPart.CFrame = ROOT
	rig:FindFirstChild("LeftHip", true).Transform = roblox.CFrame.Angles(TILT, 0, 0)
	rig:FindFirstChild("LeftKnee", true).Transform = roblox.CFrame.Angles(0, 0, math.rad(KNEE))

	local folder: any = roblox.Instance.new("Folder")
	folder.Name = "Rigs"
	local step: any = roblox.Instance.new("Part")
	step.Name = "Step"
	step.Parent = folder

	local cast: { any } = {}
	local answer: any = step
	local collision: any = {
		ray = function (origin: vector, direction: vector): any
			table.insert(cast, { origin = origin, direction = direction })

			return answer and { instance = answer, position = vector.create(origin.x, STEP_TOP, origin.z) }
		end,
	}

	local tracks: { any } = { { Animation = idle, WeightCurrent = 1 }, { Animation = nil, WeightCurrent = 0.5 } }
	local report: string = RigReadings.planting(withTracks(rig, tracks), collision, BEFORE)
	local leg: string = "turned LeftHip 22.918 deg, LeftKnee 12.000 deg, LeftAnkle 0.000 deg"
	local feet: string = "foot 1011.15 after the first pose, 1010.6500244140625 now"
	local planted: string =
		`ray hit Rigs.Step at height 1011; {leg}; {feet}; tracks playing: {TRACK_ID} weight 1, nil weight 0.5`

	local origin: vector = cast[1] and cast[1].origin
	local direction: vector = cast[1] and cast[1].direction
	if #cast ~= 1 or report ~= planted then
		return false, `planting cast {#cast} rays and reported {report}`
	elseif (roblox.Vector3.new(origin.x, origin.y, origin.z) - ORIGIN).Magnitude > CLOSE then
		return false, `planting cast from {origin}, not under the foot at {ORIGIN}`
	elseif direction.x ~= 0 or direction.y ~= DOWN or direction.z ~= 0 then
		return false, `planting cast along {direction}, not {DOWN} studs down`
	end

	answer = nil
	local missed: string = RigReadings.planting(withTracks(rig, {}), collision, BEFORE)
	if missed ~= `ray hit nil; {leg}; {feet}; tracks playing: none` then
		return false, `A ray that met nothing reported {missed}`
	end

	-- 7) The clips: three keyframes a second long, the thighs swung each way, and the marker at the middle one
	for _, swing: number in { SWING, 0 } do
		table.clear(registered)
		local marker: string? = swing > 0 and MARKER or nil
		local animation: any = RigReadings.clip(swing, marker)
		local sequence: any = registered[1]

		if #registered ~= 1 or animation.ClassName ~= "Animation" or animation.AnimationId ~= CLIP_ID then
			return false,
				`clip registered {#registered} sequences and gave {animation.ClassName} {animation.AnimationId}`
		elseif sequence.ClassName ~= "KeyframeSequence" or sequence.Loop ~= true or #sequence.added ~= #TIMES then
			return false,
				`clip registered a {sequence.ClassName} looping {sequence.Loop} with {#sequence.added} children`
		end

		for index: number, entry: any in sequence.added do
			local keyframe: any = entry.child
			local root: any = keyframe.added[1] and keyframe.added[1].child
			local hips: any = root and root.added[1] and root.added[1].child
			local z: number = swing > 0 and SIN * DIRECTIONS[index] or 0
			local y: number = swing > 0 and COS or 1
			local marked: boolean = marker ~= nil and index == 2

			if
				entry.method ~= "AddKeyframe"
				or keyframe.Time ~= TIMES[index]
				or #keyframe.added ~= (marked and 2 or 1)
			then
				return false,
					`Keyframe {index} came by {entry.method} at {keyframe.Time} with {#keyframe.added} children`
			elseif keyframe.added[1].method ~= "AddPose" or root.Name ~= "HumanoidRootPart" or root.Weight ~= 0 then
				return false, `Keyframe {index}'s root pose was {root and root.Name} weighing {root and root.Weight}`
			elseif #root.added ~= 1 or root.added[1].method ~= "AddSubPose" or hips.Name ~= "LowerTorso" then
				return false, `Keyframe {index}'s root held {#root.added} poses, not the lower torso alone`
			elseif #hips.added ~= 2 or hips.added[1].method ~= "AddSubPose" or hips.added[2].method ~= "AddSubPose" then
				return false, `Keyframe {index}'s hips held {#hips.added} poses, not two thighs`
			elseif
				not swung(hips.added[1].child, "LeftUpperLeg", z, y)
				or not swung(hips.added[2].child, "RightUpperLeg", -z, y)
			then
				return false, `Keyframe {index}'s thighs were not swung {swing} each way`
			end

			local reached: any = marked and keyframe.added[2].child
			if
				marked
				and (keyframe.added[2].method ~= "AddMarker" or reached.Name ~= MARKER or reached.Value ~= MARKER_VALUE)
			then
				return false,
					`Keyframe {index}'s marker was {reached.Name} {reached.Value}, not {MARKER} {MARKER_VALUE}`
			end
		end
	end

	return true, nil
end
