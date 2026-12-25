--[[
    What each key of the three tables a game starts Tread with takes, as
    specs the walk checks, the pairs of keys whose order is checked, and the
    names a refusal gives each table
--]]

--!strict
local SHARED_PATH: string = "shared" -- How a refusal names each table's keys
local SERVER_PATH: string = "server"
local CLIENT_PATH: string = "client"

local OPTIONAL: string = "?" -- Ends a spec's key that a game may leave out
local ANY: string = "*" -- A spec's key for every key a game names itself, such as a hit zone or a joint

local RATE: Specs = { perSecond = "positive", burst = "burst" }
local SHAPE: Specs = { from = "vector", to = "vector", radius = "positive" }
local POSTURE: Specs = { body = SHAPE, zones = { [ANY] = SHAPE }, waist = "number" }
local AIM: Specs = { [ANY] = { up = "number", side = "number", ["lead?"] = "boolean" } } -- A list, as Checks.aim holds it
local BANDS: Specs = { [ANY] = { aim = "positive", floor = "positive" } } -- A list, as Checks.bands holds it
local EDGES: Specs = { [ANY] = { enter = "positive", leave = "positive" } }
local CROWD: Specs = { size = "crowd", rate = "positive", floor = "positive" }
local UNDER_LOAD: Specs = { runs = "count", scale = "scale" }

local SHARED: Specs = {
	rates = { simulation = "positive", relay = "positive" },

	ticks = {
		standIn = "whole",
		ahead = "whole",
		queueWait = "whole",
		leadMin = "whole",
		leadMax = "whole",
		nudge = "ratio",
		resync = "whole",
		debt = "count",
	},

	step = {
		gravity = "positive",
		walk = "speed",
		sprint = "speed",
		["sprintRamp?"] = "nonNegative",
		["sprintForwardOnly?"] = "boolean",
		crouch = "speed",
		swim = "speed",
		swimSprint = "speed",
		ladder = "speed",
		ladderSprint = "speed",
		jump = "speed",
		stepHeight = "nonNegative",
		walkable = "ratio",
		standable = "ratio",
		terminal = "speed",
		landing = "nonNegative",
		airEase = "positive",
		ladderEase = "positive",
		waterEase = "positive",
		waterEntry = "ratio",
		radius = "positive",
		standing = "positive",
		crouched = "positive",
		eyeStanding = "height",
		eyeCrouched = "height",
		eyeDowned = "height",
		eyeEase = "positive",
		clearance = "positive",
		clearanceStart = "positive",
		lean = "positive",
		leanRate = "positive",
		headCone = "positive",
		ladderDrop = "drop",
		swimEnter = "positive",
		swimLeave = "positive",
		floatDepth = "nonNegative",
		crouchDepth = "positive",
		mantleHeight = "height",
		mantleReach = "positive",
		mantleTime = "positive",
		mantleArc = "nonNegative",
		["mantleExclude?"] = { [ANY] = "instance" },
		ladderJump = "speed",
		headSlide = "positive",
		lyingBox = { length = "positive", width = "positive", height = "positive", lift = "nonNegative" },

		["slide?"] = {
			start = "speed",
			boost = "nonNegative",
			friction = "nonNegative",
			slope = "ratio",
			["maxSlope?"] = "incline",
			max = "speed",
			stop = "speed",
			steer = "nonNegative",
			["hold?"] = "nonNegative",
			["momentum?"] = "nonNegative",
			["cooldown?"] = "nonNegative",
		},
	},

	tolerances = {
		Ground = "whole",
		Air = "whole",
		Swim = "whole",
		Ladder = "whole",
		Rider = "whole",
		Mantle = "whole",
	},

	hitShapes = { Stand = POSTURE, Crouch = POSTURE, Downed = POSTURE, ["bend?"] = "bend" },

	collision = {
		["ray?"] = "function",
		["sweep?"] = "function",
		["rest?"] = "function",
		["sphere?"] = "function",
		["include?"] = { [ANY] = "instance" },
	},

	["water?"] = "function",
	rules = "function",
	fields = { command = "list", rules = "list", server = "list", slot = "list", held = "list" },
}

local SERVER: Specs = {
	rates = { move = RATE, view = RATE }, -- One per inbound endpoint Schemas/Tread.volt declares, keyed by its name
	catchUp = "count",
	slots = { reserve = "reserve" },
	relevancy = { enter = "positive", leave = "positive" },

	tiers = {
		bands = BANDS,
		edges = EDGES,
		["outOfView?"] = { rate = "positive", cone = "cone", radius = "nonNegative" },
		["crowd?"] = CROWD,
		["underLoad?"] = UNDER_LOAD,
	},

	["relay?"] = {
		["changes?"] = "boolean",
		["workers?"] = "whole",
		["timeout?"] = "positive",
		["clocks?"] = "boolean",
		["budget?"] = "nonNegative",
		["split?"] = "boolean",
		["past?"] = "boolean",
	},

	["owner?"] = { ["checks?"] = "boolean" },
	weights = { near = "positive", far = "positive", shooter = "positive", cone = "positive" },
	shotNear = { rate = "positive", seconds = "positive" },
	budget = { soft = "positive", hard = "positive" },

	antiEsp = {
		aim = { Stand = AIM, Crouch = AIM, Downed = AIM },
		lookAheadMin = "nonNegative",
		lookAheadMax = "nonNegative",
		slice = "positive",
		hiddenRate = "positive",
		nearRadius = "positive",
		visibleRate = "positive",
		hold = "nonNegative",
		failOpen = "positive",
		lyingShare = "nonNegative",
		include = { [ANY] = "instance" },
		["whole?"] = "boolean",
		["terrainBlocked?"] = "function",
	},

	footsteps = {
		range = { ["walk?"] = "positive", ["sprint?"] = "positive", ["jump?"] = "positive", ["land?"] = "positive" },
		stride = { walk = "positive", sprint = "positive" },
	},

	sleepers = {
		radius = "positive",
		rays = "lyingRays",
		retest = "nonNegative",
		rate = "positive",
		hold = "nonNegative",
	},

	npcs = { near = "nonNegative", farRate = "positive", range = "positive", ["budget?"] = "nonNegative" },
	history = { seconds = "positive" },

	rewind = {
		ceiling = "positive",
		rttCap = "nonNegative",
		delayMin = "nonNegative",
		delayMax = "nonNegative",
		extra = "nonNegative",
		band = "positive",
		bandSigmas = "nonNegative",
		bandMax = "positive",
		rttSmoothing = "positive",
	},

	teleport = { timeout = "positive" },
	beforeCommand = "function",
	["prestream?"] = "function",
	["bots?"] = { rtt = "positive", ["agree?"] = "boolean" },
}

local TURN_STEPS: Specs = { left = "animation", right = "animation", ["angle?"] = "cone" }

local CLIENT: Specs = {
	["turnSteps?"] = TURN_STEPS,
	sample = "function",
	look = "function",
	rig = "model",
	joints = { [ANY] = "string" },

	-- One for each state Tread plays, and any other a game keeps beside them
	animations = {
		idle = "animation",
		walk = "animation",
		sprint = "animation",
		crouchIdle = "animation",
		crouchWalk = "animation",
		jump = "animation",
		fall = "animation",
		land = "animation",
		swimIdle = "animation",
		swim = "animation",
		climb = "animation",
		mantle = "animation",
		downed = "animation",
		crawl = "animation",
		[ANY] = "animation",
	},

	dress = "function",
	undress = "function",
	hold = "function",
	interpolation = { delay = "positive", delayMax = "positive", scaleMin = "positive", scaleMax = "positive" },

	bodies = {
		radius = "nonNegative",
		late = "nonNegative",
		minSeconds = "nonNegative",
		maxSeconds = "positive",
		check = "positive",
		settleSpeed = "nonNegative",
		pushSpeed = "nonNegative",
		pushUpBias = "number",
		jointLimits = { [ANY] = { tilt = "nonNegative", twistLower = "number", twistUpper = "number" } },
	},

	spectate = {
		outline = { fill = "color", fillTransparency = "ratio", outline = "color", outlineTransparency = "ratio" },
	},

	smoothing = {
		decay = "positive",
		snap = "nonNegative",
		["turn?"] = "nonNegative",
		["idleFeet?"] = "nonNegative",
	},
	drawDistance = { desktop = "positive", console = "positive", phone = "positive", tablet = "positive" },
	lod = { full = "nonNegative", footIk = "nonNegative", aim = "nonNegative" },
	["swimPitch?"] = "incline",
	firstPerson = { back = "nonNegative", ["swimPitch?"] = "incline", ["headShadow?"] = "boolean" },
	["rigFolder?"] = "instance", -- The rig pool checks that it is the Workspace or inside it
	["perFrame?"] = { ["switches?"] = "count", ["draws?"] = "count", ["ragdolls?"] = "count", ["builds?"] = "count" },
	["pool?"] = { spare = "count", ["recycleHidden?"] = "boolean" },
}

local SHARED_PAIRS: { Pair } = {
	{ low = "ticks.leadMin", high = "ticks.leadMax", equal = true },
	{ low = "step.standable", high = "step.walkable", equal = true },
	{ low = "step.crouched", high = "step.standing" },
	{ low = "step.clearance", high = "step.clearanceStart" },
	{ low = "step.swimLeave", high = "step.swimEnter" },
}

local SERVER_PAIRS: { Pair } = {
	{ low = "relevancy.enter", high = "relevancy.leave" },
	{ low = "budget.soft", high = "budget.hard", equal = true },
	{ low = "antiEsp.lookAheadMin", high = "antiEsp.lookAheadMax", equal = true },
	{ low = "npcs.near", high = "npcs.range", equal = true },
	{ low = "rewind.delayMin", high = "rewind.delayMax", equal = true },
	{ low = "rewind.band", high = "rewind.bandMax", equal = true },
}

local CLIENT_PAIRS: { Pair } = {
	{ low = "interpolation.delay", high = "interpolation.delayMax" },
	{ low = "interpolation.scaleMin", high = "interpolation.scaleMax", equal = true },
	{ low = "bodies.minSeconds", high = "bodies.maxSeconds" },
}

-- A key's spec: the kind of value it takes, or the specs of the table it holds by key
export type Spec = string | Specs
export type Specs = { [string]: Spec }

-- Two keys of one table, the second of which must be above the first, or at least it where equal is set
export type Pair = {
	low: string,
	high: string,
	equal: boolean?,
}

return {
	SHARED_PATH = SHARED_PATH,
	SERVER_PATH = SERVER_PATH,
	CLIENT_PATH = CLIENT_PATH,
	OPTIONAL = OPTIONAL,
	ANY = ANY,
	SHARED = SHARED,
	SERVER = SERVER,
	CLIENT = CLIENT,
	TURN_STEPS = TURN_STEPS,
	BANDS = BANDS,
	EDGES = EDGES,
	CROWD = CROWD,
	UNDER_LOAD = UNDER_LOAD,
	SHARED_PAIRS = SHARED_PAIRS,
	SERVER_PAIRS = SERVER_PAIRS,
	CLIENT_PAIRS = CLIENT_PAIRS,
}
