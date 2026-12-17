--[[
    The Occlusion scenario's numbers: where its lanes run and what stands
    across them, how long a Heartbeat may take, and the box check's seed,
    parts, places and segments
--]]

--!strict
return {
	origin = Vector3.new(4000, 600, 4000), -- Far from the dev game's content and its plaza
	spacing = 40, -- Studs between the lanes, one ray down each
	reach = 30, -- How far each ray goes, through its block halfway along it
	block = Vector3.new(8, 8, 2), -- Each part's size, thin along its ray
	ball = Vector3.new(8, 8, 8), -- The ball's, the same along every axis as a ball's must be
	turn = CFrame.Angles(math.rad(20), math.rad(30), 0), -- The turned occluder's, so its box has tilted axes
	terrain = Vector3.new(12, 12, 12), -- Each terrain block's, whole voxels at its center
	heartbeat = 5, -- Seconds each wait for a Heartbeat may take before the scenario fails

	box = {
		seed = 20261119, -- Any whole number, so every run casts the same set
		parts = 8, -- Parts at each of the check's places
		segments = 80, -- Segments cast at each part, 1,920 in all
		tries = 40, -- Candidates a part may take for each segment it needs before the check gives up on it
		spacing = 60, -- Studs between neighboring parts, past twice the farthest a part's segments reach
		margin = 40, -- Studs a place at the play bound sits inside it and inside the top of the height window
		reach = 4, -- The most studs a segment's ends run past the grown box
		ahead = Vector3.new(0, 0, 200), -- From the origin to the first part here, past every lane's ray
		sizes = { 0.04, 0.05, 0.1, 0.25, 0.5, 1, 2, 4, 8, 16 }, -- Studs along a part's axis
		grazes = { 0, 1e-4, 1e-3, 4e-3 }, -- Studs inside the shrunk box a grazing point sits
		skins = { 1e-3, 4e-3, 1e-2 }, -- Studs outside the grown skin a skin segment starts

		-- Studs outside the grown box a long segment starts, the fewest and the most, as an eye's ray to a target
		-- across the relevancy distance runs
		long = { back = 500, reach = 2000 },
	},
}
