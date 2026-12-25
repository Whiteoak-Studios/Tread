--[[
    Named capsule reads through server history and client shot placement
    at matching times, including a moving platform at the command tick
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Mount = require("../Fixtures/DevShots/Mount")
local Rig = require("../Fixtures/Server/Rig")
local Zones = require("./Zones")
local follow = require("./ZoneHands")

local Vector3: any = roblox.Vector3
local PLATFORM: number = 3
local FULL: number = 2 * math.pi
local LEAN: number = 30 -- Degrees. Wider than the dev fixture's normal limit.
local RISE: number = 0.25 -- Studs each tick
local ABOARD: vector = vector.create(1, 0.5, -1)
local LAND: vector = vector.create(-80, 5.25, 120)
local BIAS: number = FULL / 16 -- Each yaw sample's difference from the midpoint
local BYTES: number = 24 -- Bytes per packed history sample
local BOUND: number = 2.56 -- The farthest hand endpoint plus radius needs 2.543 studs from the upper endpoint

export type Probe = {
	posture: string,
	mode: string,
	riding: boolean,
	tilt: number,
	lean: number,
	server: any,
	client: any,
	shots: any,
}

local POSES = {
	{ "Stand", "Ground", "Stand" },
	{ "Crouch", "Ground", "Crouch" },
	{ "Downed", "Ground", "Downed" },
	{ "Downed", "Swim", "Crouch" },
	{ "Downed", "Air", "Downed" },
}

local ZoneReads = {}

local function platform(tick: number): vector
	return vector.create(15, 20 + tick * RISE, -20)
end

--[[
    The distance left between the sphere and the wall of the broad capsule.
    The capsule is convex, so each zone needs only its two end spheres.
--]]

function ZoneReads.margin(body: any, point: any, radius: number): number
	local axis: any = body.to - body.from
	local offset: any = point - body.from
	local lengthSquared: number = axis:Dot(axis)
	local share: number = lengthSquared > 0 and math.clamp(offset:Dot(axis) / lengthSquared, 0, 1) or 0

	return body.radius - radius - (offset - axis * share).Magnitude
end

--[[
    Largest gap between the two versions of a capsule, including the radius
--]]

function ZoneReads.gap(first: any, second: any): number
	return math.max(
		(first.from - second.from).Magnitude,
		(first.to - second.to).Magnitude,
		math.abs(first.radius - second.radius)
	)
end

--[[
    The same damage capsules as the ordinary named version, with a broad
    bound for hands rotated as part of the upper chain
--]]

function ZoneReads.attached(control: any, allowance: number): any
	local hits = Zones.new(Vector3, control, allowance)
	hits.Stand.body.radius = BOUND
	hits.Crouch.body.radius = BOUND

	return hits
end

--[[
    Trials only, in a fresh fake game's module cache. Both realms must
    use the same placement algorithm, even though their shared hash only
    covers the shape definitions.
--]]

function ZoneReads.attach(shapes: any)
	local original: any = shapes.place
	shapes.place = function (source: any, into: any, feet: vector, yaw: number, lean: number, pitch: number)
		follow(original, source, into, feet, yaw, lean, pitch)
	end
end

--[[
    Each probe lasts only until the callback returns, since both callers
    reuse their placed sets. Write each pair across the yaw wrap on land
    and across a diagonal facing when aboard.
--]]

function ZoneReads.each(hits: any, check: (Probe) -> (), attached: boolean?): number
	local client: Mount.Mounted = Mount.new({ hitShapes = hits })
	local rig: Rig.Rig = Rig.new(function (shared: any)
		shared.hitShapes = hits
		shared.step.lean = LEAN
	end)
	local server: any = rig:start()
	if attached then
		ZoneReads.attach(rig:require(rig.tread.Step.Shapes))
		ZoneReads.attach(client.rig.globals.require(client.rig.tread.Step.Shapes))
	end
	local history: any = rig:require(rig.tread.Server.History)
	local engine: any = rig:require(rig.tread.Step.Engine)
	local target: any = server:create(rig.mock:addBot("Target"), rig:at(0, 0))
	local state: any = rig:require(rig.tread.Step.State).new()
	local pose: any = client.pose
	local tick: number = 0
	local ring: number? = nil
	server:addPlatform({
		id = PLATFORM,
		boxes = { { center = Vector3.zero, size = Vector3.new(8, 1, 8) } },
		path = function (at: number): any
			return engine.toVector3(platform(at))
		end,
	})

	for _, names in POSES do
		state.posture, state.mode = names[1], names[2]
		pose.posture, pose.mode = state.posture, state.mode
		for _, id: number in { 0, PLATFORM } do
			local rider: boolean = id == PLATFORM
			local yaw: number = rider and FULL / 8 or FULL
			state.platform = id
			pose.facing = yaw % FULL
			for _, lean: number in { -LEAN, 0, LEAN } do
				pose.lean, state.lean = lean, lean
				for _, tilt: number in { -2 * hits.bend, -hits.bend, 0, hits.bend, 2 * hits.bend } do
					local pitch: number = math.rad(tilt)
					for _, turn: number in { -BIAS, BIAS } do
						tick += 1
						state.position = rider and platform(tick) + ABOARD or LAND
						state.facing = yaw + turn
						history.write(target._slot, tick, state, pitch, platform(tick))
					end

					local command: number = tick + 1
					local feet: vector = rider and platform(command) + ABOARD or LAND
					local sample: any = server:sampleAt(target, tick - 0.5, command)
					assert(sample and sample.posture == names[3], `Incorrect posture at {tick}`)
					assert(
						sample.position == engine.toVector3(feet) and sample.yaw == pose.facing,
						`Wrong frame at {tick}`
					)

					ring = ring or history.bytes()
					assert(history.bytes() == ring and ring % BYTES == 0, "History length changed during reads")
					check({
						posture = sample.posture,
						mode = names[2],
						riding = rider,
						tilt = tilt,
						lean = lean,
						server = sample,
						client = client.placed({ kind = "Player" }, feet, pitch),
						shots = client.Ballistics,
					})
				end
			end
		end
	end

	return assert(ring, "No history samples were read")
end

return ZoneReads
