--[[
    The server's sampled capsules and the shooter's placed ones agree
    through lean, pitch, yaw wrap and a platform offset. Each body holds
    every zone at both ends and preserves shots grazing the zones
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Direct = require("../../Fixtures/DevShots/Direct")
local Harness = require("../../Fixtures/DevShared/Harness")
local Mount = require("../../Fixtures/DevShots/Mount")
local Rig = require("../../Fixtures/Server/Rig")

local Vector3: any = roblox.Vector3
local RIGHT: any = Vector3.new(1, 0, 0)
local REACH: number = 4 -- Studs to each side of the zone
local EDGE: number = 0.002 -- Studs either side of tangency, clear of float32 rounding
local ROUNDING: number = 0.00005 -- A few float32 steps at 128 studs, far below the Downed body's 0.01 stud margin
local SAME: number = 0.0002 -- Studs, allowing the history's pitch quantization as well as float32 placement
local TURN: number = 2 * math.pi
local HALF_ARC: number = TURN / 32 -- Each side of a yaw in the history, crossing zero on one pair
local TURNED: number = TURN / 8
local LIFT: number = 1 -- The platform id
local RISE: number = 0.125 -- Studs a tick
local RIDER: vector = vector.create(1.5, 0.5, -2) -- The rider's feet in the platform's frame
local LAND: vector = vector.create(-60.5, 7.25, 110.5)

type Pose = { posture: string, mode: string, hit: string }

local POSES: { Pose } = {
	{ posture = "Stand", mode = "Ground", hit = "Stand" },
	{ posture = "Crouch", mode = "Ground", hit = "Crouch" },
	{ posture = "Downed", mode = "Ground", hit = "Downed" },
	{ posture = "Downed", mode = "Swim", hit = "Crouch" },
}

local function platform(tick: number): vector
	return vector.create(100, 20 + RISE * tick, -30)
end

local function apart(a: any, b: any): boolean
	return a.radius ~= b.radius or (a.from - b.from).Magnitude > SAME or (a.to - b.to).Magnitude > SAME
end

-- Both end spheres must fit. The body is convex, so it then holds the whole capsule between them
local function check(ballistics: any, placed: any): string?
	local body: any = placed.body
	local axis: any = body.to - body.from
	local squared: number = axis:Dot(axis)
	for name: string, zone: any in placed.zones do
		local normal: any = (zone.to - zone.from):Cross(RIGHT).Unit
		for _, point: any in { zone.from, zone.to } do
			local offset: any = point - body.from
			local share: number = squared > 0 and math.clamp(offset:Dot(axis) / squared, 0, 1) or 0
			local need: number = (offset - axis * share).Magnitude + zone.radius
			if need > body.radius + ROUNDING then
				return `{name} at {point} needs {need} studs, past the body's {body.radius}`
			end

			-- Even on a miss of this zone the ray may enter another one
			for _, margin: number in { -EDGE, EDGE } do
				local origin: any = point + normal * (zone.radius + margin) - RIGHT * REACH
				local entry: number? = ballistics.enter(origin, RIGHT, REACH * 2, zone)
				if (entry ~= nil) ~= (margin < 0) then
					return `{name} at {point}, ray {margin} from its edge entered at {entry}`
				end

				local _, _, failure: string? = Direct(ballistics, placed, origin, RIGHT, REACH * 2)
				if failure then
					return `{name} at {point}, ray {margin} from its edge, {failure}`
				end
			end
		end
	end

	return nil
end

local function compare(mounted: Mount.Mounted, sample: any, drawn: any, posture: string): string?
	if not sample or sample.posture ~= posture then
		return `Expected {posture}, sampled {sample and sample.posture}`
	elseif apart(sample.body, drawn.body) then
		return "The bodies differed"
	end

	for _, name: string in { "head", "chest", "legs" } do
		if apart(sample.zones[name], drawn.zones[name]) then
			return `The {name} capsules differed`
		end
	end

	local failure: string? = check(mounted.Ballistics, sample)
	if failure then
		return `Server, {failure}`
	end

	failure = check(mounted.Ballistics, drawn)
	return failure and `Client, {failure}`
end

return function (): (boolean, string | nil)
	local shared: any = Harness.load().shared
	local mounted: Mount.Mounted = Mount.new({ hitShapes = shared.hitShapes })
	local rig: Rig.Rig = Rig.new(function (config: any)
		config.hitShapes = shared.hitShapes
		config.step.lean = shared.step.lean
	end)
	local server: any = rig:start()
	local history: any = rig:require(rig.tread.Server.History)
	local engine: any = rig:require(rig.tread.Step.Engine)
	local target: any = server:create(rig.mock:addBot("Target"), rig:at(0, 0))
	local state: any = rig:require(rig.tread.Step.State).new()
	local pose: any = mounted.pose
	local lean: number = shared.step.lean
	local bend: number = shared.hitShapes.bend
	local tick: number = 0

	server:addPlatform({
		id = LIFT,
		boxes = { { center = Vector3.zero, size = Vector3.new(8, 1, 8) } },
		path = function (at: number): any
			return engine.toVector3(platform(at))
		end,
	})

	for _, given: Pose in POSES do
		state.posture, state.mode = given.posture, given.mode
		pose.posture, pose.mode = given.posture, given.mode

		for _, tilt: number in { -lean, 0, lean } do
			state.lean, pose.lean = tilt, tilt
			for _, degrees: number in { -2 * bend, -bend, 0, bend, 2 * bend } do
				local pitch: number = math.rad(degrees)

				for _, id: number in { 0, LIFT } do
					state.platform = id
					local yaw: number = id == LIFT and TURNED or TURN

					for _, arc: number in { -HALF_ARC, HALF_ARC } do
						tick += 1
						local at: vector = platform(tick)
						state.position = id == LIFT and at + RIDER or LAND
						state.facing = yaw + arc
						history.write(target._slot, tick, state, pitch, at)
					end

					-- The command tick places a rider in the world. Targets.strike skips riders, so exercise the
					-- shooter's placement directly with those feet
					local command: number = tick + 1
					local feet: vector = id == LIFT and platform(command) + RIDER or LAND
					local sample: any = server:sampleAt(target, tick - 0.5, command)
					if not sample or sample.position ~= engine.toVector3(feet) or sample.yaw ~= yaw % TURN then
						return false, `Missing or misplaced sample at tick {tick - 0.5} on platform {id}`
					end

					pose.facing = yaw - TURN
					local drawn: any = mounted.placed({ kind = "Player" }, feet, pitch)
					local failure: string? = compare(mounted, sample, drawn, given.hit)
					if failure then
						return false,
							`{given.mode} {given.posture}, lean {tilt}, pitch {degrees}, platform {id}. {failure}`
					end
				end
			end
		end
	end

	-- A woken sleeper's lying history and a drawn sleeper, even with the standing posture still on the client
	tick += 1
	history.seed(target._slot, tick, { epoch = 0, position = LAND, platform = 0, yaw = TURNED })
	pose.posture, pose.mode, pose.facing, pose.lean = "Stand", "Ground", TURNED, 0
	local lying: any = mounted.placed({ kind = "Sleeper" }, LAND, 0)
	local failure: string? = compare(mounted, server:sampleAt(target, tick), lying, "Downed")
	if failure then
		return false, `Lying. {failure}`
	end

	return true, nil
end
