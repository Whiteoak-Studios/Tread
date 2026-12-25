--[[
    Tests the two directions independently on 527 walls, then samples
    moving postures, shifted eyes, widened points and rotated lying boxes
    on a fresh scheduler.
--]]

--!strict
local SightReplay = require("./SightReplay")

local SPAN: number = 20
local HEIGHT_STEPS: number = 20
local WALL_HALF: number = 0.05
local SETTLED: number = 4.15625
local PLAYER: number = 6
local LYING: number = 3

local DirectedAim = {}

local function walls(settled: boolean, sink: ((any) -> ())?)
	local scene: any = SightReplay.new(sink)
	local eye: string = settled and "settled" or "initial"
	if settled then
		scene.harness.states[scene.first].eyeHeight = SETTLED
		scene.harness.states[scene.second].eyeHeight = SETTLED
	end
	local left: { boolean } = {}
	local both: number, neither: number, forward: number, backward: number = 0, 0, 0, 0
	for _, direction: string in { "forward", "reverse" } do
		if direction == "forward" then
			scene.capture(scene.viewer, scene.second, "Stand", PLAYER)
		else
			scene.capture(scene.reverse, scene.first, "Stand", PLAYER)
		end

		for x: number = 2, SPAN - 2 do
			for step: number = 70, 100 do
				local top: number = step / HEIGHT_STEPS
				scene.reset()
				scene.wall(vector.create(x, top - 5, 0), vector.create(2 * WALL_HALF, 10, 12))
				local answer: boolean = scene.compare(`{eye}-{direction}-{x}-{top}`).open
				local key: number = x * 1000 + step
				if direction == "forward" then
					left[key] = answer
				elseif left[key] and answer then
					both += 1
				elseif left[key] then
					forward += 1
				elseif answer then
					backward += 1
				else
					neither += 1
				end
			end
		end
	end

	local oneWay: number = settled and 62 or 60
	assert(both == (settled and 312 or 316) and neither == 91 and forward == oneWay and backward == oneWay)
end

function DirectedAim.walls(sink: ((any) -> ())?)
	walls(true, sink)
	walls(false, sink)
end

function DirectedAim.motion(sink: ((any) -> ())?)
	local scene: any = SightReplay.new(sink)
	local harness: any = scene.harness
	local left: any, right: any = harness.states[scene.first], harness.states[scene.second]
	left.velocity = vector.create(0, 0, 5)
	right.velocity = vector.create(6, 0, 8)
	left.lean, right.lean = 20, -20

	local function check(label: string)
		scene.reset()
		scene.compare(`{label}-clear`, true)
		local wall: any = scene.wall(vector.create(10, 2, 0), vector.create(1, 16, 16), math.pi / 8)
		local closed: any = scene.compare(`{label}-closed`, false)
		assert(closed.proof.casts == 1)
		wall.Size = wall.Size / 3
		scene.compare(`{label}-partial`)
		scene.reset()
		scene.compare(`{label}-removed`, true)
	end

	for _, pose: string in { "Stand", "Crouch", "Downed", "Swim" } do
		local posture: string = pose == "Swim" and "Stand" or pose
		local mode: string = pose == "Swim" and "Swim" or "Ground"
		left.posture, right.posture = posture, posture
		left.mode, right.mode = mode, mode
		scene.capture(scene.viewer, scene.second, pose, PLAYER)
		local delta: vector = scene.origins[4] - scene.origins[1]
		assert(vector.magnitude(delta - vector.create(0, 0, 1)) < 1e-5)
		assert(vector.magnitude(scene.ends[2] - scene.ends[3]) > 6)
		if pose == "Swim" then
			assert(scene.ends[1].y == 3)
		end
		check(`{pose}-forward`)
		scene.capture(scene.reverse, scene.first, pose, PLAYER)
		check(`{pose}-reverse`)
	end

	for _, kind: string in { "Sleeper", "Body" } do
		local slot: number = harness:body(kind, vector.create(SPAN, 0, 0))
		for _, facing: number in { 0, math.pi / 4, math.pi / 2, math.pi } do
			harness.states[slot].facing = facing
			scene.capture(scene.viewer, slot, kind, LYING)
			local axis: vector = scene.ends[1] - scene.ends[3]
			assert(math.abs(vector.magnitude(axis) - 5) < 1e-5)
			check(`{kind}-{facing}`)
		end
	end
end

return DirectedAim
