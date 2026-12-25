--[[
    Directed wall, aperture and seam checks on the current standing
    rays. Each wall configuration is a new geometry revision.
--]]

--!strict
local SightReplay = require("./SightReplay")

local X: number = 10
local HALF: number = 0.05
local EXTENT: number = 8
local HEIGHT: number = 20
local POINTS: number = 6

return function (sink: ((any) -> ())?)
	local scene: any = SightReplay.new(sink)
	scene.capture(scene.viewer, scene.second, "Stand", POINTS)
	assert(scene.compare("open", true).proof.casts == 1)
	scene.wall(vector.create(X, 0, 0), vector.create(1, HEIGHT, HEIGHT))
	assert(scene.compare("closed", false).proof.proofs == POINTS - 1)

	local function panel(low: number, high: number, left: number, right: number)
		local center: vector = vector.create(X, (low + high) / 2, (left + right) / 2)
		scene.wall(center, vector.create(0.125, high - low, right - left))
	end

	-- Four panels form a square window at one aim point, then between the points.
	for point: number = 1, POINTS + 1 do
		local at: vector = point <= POINTS and (scene.origins[point] + scene.ends[point]) / 2
			or vector.create(X, 4, 0.4)
		scene.reset()
		panel(-EXTENT, at.y - HALF, -EXTENT, EXTENT)
		panel(at.y + HALF, EXTENT, -EXTENT, EXTENT)
		panel(at.y - HALF, at.y + HALF, -EXTENT, at.z - HALF)
		panel(at.y - HALF, at.y + HALF, at.z + HALF, EXTENT)
		local row: any = scene.compare(`window-{point}`, point <= POINTS)
		for index: number, segment: any in row.segments do
			assert(segment.blocked == (index ~= point))
		end
	end

	local seen: number, reference: number, trial: number = 0, 0, 0
	for step: number = -70, 70 do
		scene.reset()
		for side: number = -1, 1, 2 do
			local edge: number = step / 100 + HALF * side
			local center: vector = vector.create(X, 0, (edge + side * EXTENT) / 2)
			scene.wall(center, vector.create(0.25, HEIGHT, EXTENT - edge * side))
		end
		local row: any = scene.compare(`slit-{step}`)
		seen += row.open and 1 or 0
		reference += row.reference
		trial += row.proof.casts
	end
	assert(seen == 37 and reference == 757, `Saw {seen} opening samples with {reference} casts`)
	assert(trial < reference)

	for _, yaw: number in { 0, math.pi / 12, -math.pi / 5 } do
		scene.reset()
		scene.wall(vector.create(9, 2, -2), vector.create(0.5, HEIGHT, 4), yaw)
		scene.wall(vector.create(11, 2, 2), vector.create(0.5, HEIGHT, 4), -yaw)
		scene.compare(`staggered-{yaw}`)
	end
	scene.reset()
	scene.wall(vector.create(X, 0, 0), vector.create(0.02, HEIGHT, HEIGHT))
	assert(scene.compare("thin", false).proof.proofs == 0)
	scene.reset()
	scene.wall(scene.origins[1], vector.create(2, 2, 2))
	assert(scene.compare("inside", true).proof.casts == 1)

	-- The expanded eye must not prove a ray which starts inside the blocker.
	scene.reset()
	scene.harness.states[scene.first].velocity = vector.create(50, 0, 0)
	scene.capture(scene.viewer, scene.second, "Stand", POINTS)
	scene.wall(vector.create(X, 0, 0), vector.create(1, HEIGHT, HEIGHT))
	local lead: any = scene.compare("inside-leading", true)
	assert(lead.reference == 4 and lead.proof.clear == 4 and lead.proof.casts == 2)
end
