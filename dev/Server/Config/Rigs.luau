--[[
    The Rigs scenario's numbers: where its floor, step and rigs stand, how
    each rig is posed and which clip each state plays, how long each check
    waits, and how near each reading must come
--]]

--!strict
return {
	height = 1010, -- Studs; the floor's top, above the 1,000 no content reaches
	floor = Vector3.new(60, 1, 60), -- The floor's size
	step = Vector3.new(1.5, 1, 2), -- The step's size, under rig A's left foot alone
	stepX = -10.75, -- Where the step's center stands along X
	aX = -10, -- Where each rig stands along X
	bX = 10,

	near = 0, -- Studs from the eye each rig is posed at, so it draws in full detail
	past = 1, -- Studs past the draw distance rig A is posed at to leave Workspace
	pitch = 0.4, -- Radians rig A aims up by
	level = 0, -- Radians every other pose aims up by
	lean = 12, -- Degrees rig A leans right by
	ahead = 0, -- Rig A's facing, which looks along -Z
	turned = math.pi / 2, -- Rig B's facing, which looks along -X
	walkSpeed = 10, -- Studs a second rig A walks at, in place

	clipLength = 1, -- Seconds each registered clip runs before it loops
	swing = 0.5, -- Radians the walk clip swings each thigh by
	still = 0, -- Radians the still clip swings each thigh by
	marker = { name = "Step", value = "left" }, -- What the walk clip's middle keyframe raises

	-- The states the pool's animation map takes a clip for, and those of them the walk clip plays
	states = {
		"idle",
		"walk",
		"sprint",
		"crouchIdle",
		"crouchWalk",
		"jump",
		"fall",
		"land",
		"swimIdle",
		"swim",
		"climb",
		"mantle",
		"downed",
		"crawl",
	},
	walking = { walk = true, sprint = true, crouchWalk = true, crawl = true, swim = true } :: { [string]: boolean },

	settle = 0.5, -- Seconds the still rigs are posed before they are measured
	readings = 7, -- How many times rig A's planted foot is read on the step
	readEvery = 0.25, -- Seconds between those readings, so the seven span 1.5 s
	markerSeconds = 3, -- How long rig A walks waiting for its marker
	ragdollMargin = 1, -- Seconds past bodies.maxSeconds the scenario waits for a freeze

	angleTolerance = 0.5, -- Degrees
	footTolerance = 0.2, -- Studs
	placeTolerance = 0.01, -- Studs
	pushed = 0.25, -- Studs the pushed torso must cross before it freezes
	fell = 1, -- Studs the torso must fall
	listed = ", ", -- Between the items of one list in a printed line or a problem
}
