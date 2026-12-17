--[[
    The bot harness's scenarios by name: the groups of bots and bodies each
    builds, the areas they spawn and roam in, and where its viewer stands
--]]

--!strict
local Config = require(script.Parent)

type Area = Config.Area
type Scenario = Config.Scenario

-- The A0 arm's areas, so B's runs stand their bots where A0's stand
local MAP: Area = { center = Vector3.new(0, 0, 0), size = Vector2.new(2000, 2000) }
local CITY: Area = { center = Vector3.new(3900, 0, 0), size = Vector2.new(600, 600) }
local PLAZA: Area = { center = Vector3.new(3880, 0, -45), size = Vector2.new(100, 60) }
local FIGHT: Area = { center = Vector3.new(0, 0, 0), size = Vector2.new(100, 100) }

-- S9's spread sleepers' square, about 50.5 of them within the 500-stud reveal radius of any map viewer, on the island
local SPREAD: Area = { center = Vector3.new(0, 0, 0), size = Vector2.new(5400, 5400) }

-- The spread loads' square, its bots one to a cell over it, so players stand spread out rather than bunched
local FIELD_SIDE: number = 4000 -- Studs along each of its sides
local FIELD: Area = { center = Vector3.new(0, 0, 0), size = Vector2.new(FIELD_SIDE, FIELD_SIDE) }

-- The verdict memory run's rooms, 9 by 9 of 30 studs, far from every other load and under the wire's height bound
local ROOMS_SIDE: number = 270 -- Studs along each of its sides
local ROOMS: Area = { center = Vector3.new(-4000, 1010, 0), size = Vector2.new(ROOMS_SIDE, ROOMS_SIDE) }

local BOTS: number = 149 -- A 150-slot server's players beside the one real client
local IN_CITY: number = 60 -- S3's bots on the plaza, the rest spread over the map
local CHEATERS: number = 8 -- S7's bots of each cheat, the honest rest roaming beside them
local CHEATS: number = 6 -- S7's cheats, one group each
local NPCS: number = 32 -- Frontier Zero's maxAwake, the most NPCs awake at once
local CITY_SLEEPERS: number = 125 -- The estimate's hotspot, the sleepers one city viewer has within 500 studs
local SPREAD_SLEEPERS: number = 1875 -- The rest of S9's 2,000
local MODERATORS: number = 4 -- S10's spectating moderators, the map group cut by as many
local SCALE: number = 299 -- G10's 300 players beside the one real client
local IN_CITY_SCALED: number = 120 -- S3x300's bots on the plaza, S3's share of the city at SCALE, the rest on the map
local TEAM: number = 1 -- G5's one team, which every bot and real player shares
local STILL: number = 75 -- Rooms150's bots standing still, the rest of its bots walking

local SCENARIOS: { [string]: Scenario } = {
	S0 = { groups = {}, viewer = MAP.center, follow = false, storm = false },

	S1 = {
		groups = { { name = "idle", count = BOTS, spawn = MAP } },
		viewer = MAP.center,
		follow = true,
		storm = false,
	},

	S2 = {
		groups = { { name = "roam", count = BOTS, spawn = MAP, roam = MAP } },
		viewer = MAP.center,
		follow = true,
		storm = false,
	},

	S3 = {
		groups = {
			{ name = "city", count = IN_CITY, spawn = PLAZA, roam = CITY },
			{ name = "map", count = BOTS - IN_CITY, spawn = MAP, roam = MAP },
		},
		viewer = PLAZA.center,
		follow = false,
		storm = false,
	},

	S4 = {
		groups = { { name = "fight", count = BOTS, spawn = FIGHT, roam = FIGHT } },
		viewer = FIGHT.center,
		follow = true,
		storm = false,
	},

	S5 = {
		groups = { { name = "storm", count = BOTS, spawn = MAP, roam = MAP } },
		viewer = MAP.center,
		follow = true,
		storm = true,
	},

	S6 = {
		groups = {
			{ name = "lossy", count = BOTS, spawn = MAP, roam = MAP, lag = { 0, 0.15 }, loss = { 0, 0.05 } },
		},
		viewer = MAP.center,
		follow = true,
		storm = false,
	},

	S7 = {
		groups = {
			-- A lag switch is thrown while sprinting, and a crouched bot stays crouched through its lost packets
			{ name = "lagSwitch", count = CHEATERS, spawn = MAP, roam = MAP, sprint = true, cheat = "lagSwitch" },
			{ name = "relabel", count = CHEATERS, spawn = MAP, roam = MAP, cheat = "relabel" },
			{ name = "tamper", count = CHEATERS, spawn = MAP, roam = MAP, cheat = "tamper" },
			{ name = "crouchLoss", count = CHEATERS, spawn = MAP, roam = MAP, crouch = true, cheat = "crouchLoss" },
			{ name = "freeze", count = CHEATERS, spawn = MAP, roam = MAP, cheat = "freeze" },
			{ name = "longMove", count = CHEATERS, spawn = MAP, roam = MAP, cheat = "longMove" },
			{ name = "honest", count = BOTS - CHEATS * CHEATERS, spawn = MAP, roam = MAP },
		},
		viewer = MAP.center,
		follow = true,
		storm = false,
		stall = 0.5,
	},

	-- G8's load: S3's layout with the city group sprinting, so its bots cross the block's occluders quickly
	G8 = {
		groups = {
			{ name = "city", count = IN_CITY, spawn = PLAZA, roam = CITY, sprint = true },
			{ name = "map", count = BOTS - IN_CITY, spawn = MAP, roam = MAP },
		},
		viewer = PLAZA.center,
		follow = false,
		storm = false,
	},

	-- G3's loads: S3 and S4 with Frontier Zero's awake NPCs beside them, built after the bots so a seed's bots match
	S3Npcs = {
		groups = {
			{ name = "city", count = IN_CITY, spawn = PLAZA, roam = CITY },
			{ name = "map", count = BOTS - IN_CITY, spawn = MAP, roam = MAP },
			{ name = "npcs", kind = "npc", count = NPCS, spawn = PLAZA, roam = CITY },
		},
		viewer = PLAZA.center,
		follow = false,
		storm = false,
	},

	S4Npcs = {
		groups = {
			{ name = "fight", count = BOTS, spawn = FIGHT, roam = FIGHT },
			{ name = "npcs", kind = "npc", count = NPCS, spawn = FIGHT, roam = FIGHT },
		},
		viewer = FIGHT.center,
		follow = true,
		storm = false,
	},

	-- G9's sleepers: S3's layout with 2,000 sleepers lying over the city and spread across the map
	S9 = {
		groups = {
			{ name = "city", count = IN_CITY, spawn = PLAZA, roam = CITY },
			{ name = "map", count = BOTS - IN_CITY, spawn = MAP, roam = MAP },
			{ name = "citySleepers", kind = "sleeper", count = CITY_SLEEPERS, spawn = CITY },
			{ name = "spreadSleepers", kind = "sleeper", count = SPREAD_SLEEPERS, spawn = SPREAD },
		},
		viewer = PLAZA.center,
		follow = false,
		storm = false,
	},

	-- G9's spectate: S3's layout with moderators parked on the plaza, each watching one of the first city bots
	S10 = {
		groups = {
			{ name = "city", count = IN_CITY, spawn = PLAZA, roam = CITY },
			{ name = "map", count = BOTS - IN_CITY - MODERATORS, spawn = MAP, roam = MAP },
			{ name = "moderators", count = MODERATORS, spawn = PLAZA, spectate = "city" },
		},
		viewer = PLAZA.center,
		follow = false,
		storm = false,
	},

	-- G10's 300 players as S2 spreads them, with the awake NPCs, then the same with every NPC idle
	G10 = {
		groups = {
			{ name = "roam", count = SCALE, spawn = MAP, roam = MAP },
			{ name = "npcs", kind = "npc", count = NPCS, spawn = MAP, roam = MAP },
		},
		viewer = MAP.center,
		follow = true,
		storm = false,
	},

	G10Rung2 = {
		groups = {
			{ name = "roam", count = SCALE, spawn = MAP, roam = MAP },
			{ name = "npcs", kind = "npc", count = NPCS, spawn = MAP, roam = MAP, awake = false },
		},
		viewer = MAP.center,
		follow = true,
		storm = false,
	},

	-- G5's load: S4's fight with every bot on one team, so anti-ESP hides none from the real players beside them
	G5 = {
		groups = { { name = "fight", count = BOTS, spawn = FIGHT, roam = FIGHT, team = TEAM } },
		viewer = FIGHT.center,
		follow = true,
		storm = false,
	},

	-- The versus run's 300 players: S3's city mix scaled to SCALE bots, and S4's fight with SCALE in its square
	S3x300 = {
		groups = {
			{ name = "city", count = IN_CITY_SCALED, spawn = PLAZA, roam = CITY },
			{ name = "map", count = SCALE - IN_CITY_SCALED, spawn = MAP, roam = MAP },
		},
		viewer = PLAZA.center,
		follow = false,
		storm = false,
	},

	S4x300 = {
		groups = { { name = "fight", count = SCALE, spawn = FIGHT, roam = FIGHT } },
		viewer = FIGHT.center,
		follow = true,
		storm = false,
	},

	-- The spread loads: 150 and 300 players evenly over the square around the real player, a cell each
	Spread150 = {
		groups = { { name = "spread", count = BOTS, spawn = FIELD, roam = FIELD, cells = true } },
		viewer = FIELD.center,
		follow = true,
		storm = false,
	},

	Spread300 = {
		groups = { { name = "spread", count = SCALE, spawn = FIELD, roam = FIELD, cells = true } },
		viewer = FIELD.center,
		follow = true,
		storm = false,
	},

	-- The verdict memory run's load: still bots and walkers each a room of the same grid, so a room holds one of each
	-- at most, a walker's goals inside its room, on no team and following no one
	Rooms150 = {
		groups = {
			{ name = "still", count = STILL, spawn = ROOMS, cells = true },
			{ name = "walking", count = BOTS - STILL, spawn = ROOMS, roam = ROOMS, cells = true },
		},
		viewer = ROOMS.center,
		follow = false,
		storm = false,
	},
}

return SCENARIOS
