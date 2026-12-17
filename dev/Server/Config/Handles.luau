--[[
    The Handles scenario's numbers: where its floor stands, where its NPC
    and character are built on it, what its queries reach, and how long
    each wait may run before it fails
--]]

--!strict
return {
	top = 1010, -- Studs: above the 1,000 no content reaches, and inside the record's 1,024-stud window
	floor = Vector3.new(80, 2, 60),
	lift = 0.5, -- Studs over the floor the character is built at
	drop = 6, -- Studs over the floor the NPC is built at, past the landing airtime
	npcX = -10, -- Where along X the NPC is built, the character at 0
	standIns = 10, -- The bot's stand-in reports to see before the checks, half a second at 20 Hz
	seconds = 10, -- The longest each wait runs before it fails
	range = 5, -- Studs the range queries reach around each body
	box = Vector3.new(1, 4, 1), -- The overlap query's box
	away = 20, -- Studs off the character the second overlap box sits
}
