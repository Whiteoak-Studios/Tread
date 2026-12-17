--[[
    The Wiring scenario's numbers: its floor and where each bot's character
    is built on it, the occluders and the platform it places, the rechecks
    verdict memory's holds allow, and how long each wait may run
--]]

--!strict
return {
	top = 1010, -- Studs: above the 1,000 no content reaches, and inside the record's 1,024-stud window
	floor = Vector3.new(120, 2, 80),
	lift = 0.5, -- Studs over the floor each bot's character is built at
	drop = 10, -- Studs above the floor the sleeper is made, before it is moved down to it

	-- Where each bot's character is built across the floor from its middle, the viewer's target behind the occluder
	-- from it, with where the mover is teleported, the sleeper made and the platform stands
	spots = {
		viewer = Vector3.new(0, 0, 0),
		target = Vector3.new(10, 0, 0),
		moderator = Vector3.new(-10, 0, 0),
		victim = Vector3.new(0, 0, 15),
		mover = Vector3.new(0, 0, -15),
		moved = Vector3.new(30, 0, -15),
		sleeper = Vector3.new(-30, 0, 15),
		platform = Vector3.new(-30, 0, -20),
	},

	occluder = Vector3.new(1, 30, 30), -- Across every ray between the viewer and its target
	aside = Vector3.new(0, 0, 60), -- From the viewer's line to where the moved occluder waits, off every ray
	push = Vector3.new(0, 0, 1), -- The victim's death's

	platform = {
		id = 127, -- The highest id, which the dev game's own platforms leave free
		size = Vector3.new(8, 1, 8),
		rise = 0.1, -- Studs a tick the platform rises once called
		top = 5, -- Studs above the floor it stops at, so the rider stays inside the record's 1,024-stud window
		ridden = 1, -- Studs the rider must rise on it before the ride counts
	},

	rechecks = 2, -- Visible rechecks past the hold: by the first a fresh answer has hidden the pair, then room
	reveals = 3, -- Rechecks and relay ticks a fresh answer gets: in process, the workers' landing, then room
	seconds = 10, -- The longest each wait runs before it fails
	settle = 1, -- Seconds the bodies get to land and anti-ESP to test each pair
	close = 0.1, -- Studs a place may sit from where it should
}
