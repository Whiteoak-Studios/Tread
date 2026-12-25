--[[
    The state anti-ESP's files share: the constants two of them read, each
    slot's kind, life and team, every sight, pair and sleeper group, the
    queues and heaps pairs wait in, and the scalars two files read
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Constants)
local Relay = require(script.Parent.Parent.Relay)
local State = require(script.Parent.Parent.Parent.Step.State)
local Types = require(script.Parent.Parent.Config.Types.AntiEsp)

local SLOTS: number = Constants.SLOTS
local PLAYER_RAYS: number = Constants.PLAYER_RAYS -- The rays a player pair's test has
local NONE: number = 0 -- No pair, group, kind or heap, in every index and link
local DUE_NOW: number = -math.huge -- A due time every slice has reached

-- A slot's kind as anti-ESP keeps it
local PLAYER: number = 1
local LYING: number = 2 -- A sleeper or a body
local NPC: number = 3

-- A sleeper group's state
local WAITING: number = 1 -- Its viewer is within the retest distance of where it stood at the group's tests
local TIMED: number = 2 -- Its viewer walked past that before the rate allowed, so a timer waits for the rate
local TRIGGERED: number = 3 -- Its viewer walked past it with the rate allowing, so its pairs went due

-- The due heap a waiting pair is in, its place in dues
local HIDDEN_DUE: number = 1
local VISIBLE_DUE: number = 2
local LYING_DUE: number = 3

-- A pair's verdict, why it is sent or why not, every one that hides it at HIDDEN or above, so one compare answers
local CLEAR: number = 1 -- Its last test found a ray open
local HOLD: number = 2 -- Its last test found every ray blocked, inside the hold since a test found it open
local FAIL_OPEN: number = 3 -- It went untested past the fail-open time while hidden, and is sent untested since
local HIDDEN: number = 4 -- Its last test found every ray blocked past the hold
local UNTESTED: number = 5 -- A new pair or a new life, hidden until its first test

type Heap = Types.Heap
type Keeps = Types.Keeps
type Key = Types.Key
type Queue = Types.Queue
type Sight = Types.Sight
type State = State.State
type Viewer = Relay.Viewer
type WholeState = Types.WholeState
type World = State.World

-- The schedules whose due times come in the order they are set, as the schedule's clock never runs back, so each
-- interval keeps a queue of its own. The near queue holds server ticks in place of times, each the tick after the one
-- its pair's test was aimed at
local NowQueue: Queue = { ids = {}, stamps = {}, times = {}, head = 1, tail = 0 }
local HiddenQueue: Queue = { ids = {}, stamps = {}, times = {}, head = 1, tail = 0 }
local NearQueue: Queue = { ids = {}, stamps = {}, times = {}, head = 1, tail = 0 }
local VisibleQueue: Queue = { ids = {}, stamps = {}, times = {}, head = 1, tail = 0 }

-- The due pairs waiting to be tested, kept across slices: hidden player pairs by their squared distance when they
-- came due, and the visible and lying ones by when they were last tested
local HiddenDue: Heap = { ids = {}, stamps = {}, keys = {}, count = 0, stale = 0 }
local VisibleDue: Heap = { ids = {}, stamps = {}, keys = {}, count = 0, stale = 0 }
local LyingDue: Heap = { ids = {}, stamps = {}, keys = {}, count = 0, stale = 0 }

local Store = {
	NONE = NONE,
	DUE_NOW = DUE_NOW,
	PLAYER = PLAYER,
	LYING = LYING,
	NPC = NPC,
	WAITING = WAITING,
	TIMED = TIMED,
	TRIGGERED = TRIGGERED,
	HIDDEN_DUE = HIDDEN_DUE,
	VISIBLE_DUE = VISIBLE_DUE,
	LYING_DUE = LYING_DUE,
	CLEAR = CLEAR,
	HOLD = HOLD,
	FAIL_OPEN = FAIL_OPEN,
	HIDDEN = HIDDEN,
	UNTESTED = UNTESTED,

	-- Each slot's kind and generation by its slot plus 1, kept from the slot table's changes, so an ask calls nothing
	kindOf = table.create(SLOTS, NONE),
	serial = 0, -- Local identities never wrap with the wire generation
	lifetime = table.create(SLOTS, 0),
	lifeOf = table.create(SLOTS, 0),
	changesOf = table.create(SLOTS, 0), -- Its changes since start, after which a kept eye is found again

	-- Each slot's team, kept with the life it was given for
	teamValues = buffer.create(SLOTS * 8), -- f64
	teamLives = buffer.create(SLOTS), -- u8: the generation plus 1 it was set for, 0 for none

	sightOf = {} :: { [Key]: number }, -- Each viewer's place in sights
	sights = {} :: { Sight },
	freeSights = {} :: { number },

	-- While a relay round is out, every change to anti-ESP's state made since its hold, run in arrival order at its
	-- release
	held = {} :: { () -> () },

	-- Every pair by its index, each field an array, and the indexes a dropped pair left free
	pairSights = {} :: { number }, -- Its viewer's place in sights, NONE while free
	pairSlots = {} :: { number }, -- Its target's slot
	pairLives = {} :: { number }, -- Local lifetime of the target
	immediate = {} :: { number }, -- Stamp of the last immediate recheck requested by a cover edit
	pairLying = {} :: { boolean }, -- A sleeper or body, on the sleepers' schedule
	pairVerdicts = {} :: { number }, -- Why it is sent, or why not
	pairChecked = {} :: { number }, -- When it was last tested, made or moved to another schedule
	pairTicks = {} :: { number }, -- The server tick its last test was aimed at
	pairSeen = {} :: { number }, -- When a test last found it visible, -math.huge for never
	pairAsked = {} :: { number }, -- The round the relay last asked about it
	pairStamps = {} :: { number }, -- Moves on at each change of its schedule, so only its newest entry counts
	pairHeaped = {} :: { number }, -- The due heap it waits in under its stamp, NONE for none
	pairGroups = {} :: { number }, -- The sleeper group it was last tested in, NONE for none
	pairNext = {} :: { number }, -- Its neighbors in that group
	pairPrevious = {} :: { number },
	freePairs = {} :: { number },

	-- Each sleeper group by its index: one viewer's sleeper pairs tested in one slice, which share where it stood then
	groupSights = {} :: { number }, -- Its viewer's place in sights, NONE while free
	groupFrom = {} :: { vector },
	groupChecked = {} :: { number },
	groupStates = {} :: { number },
	groupStamps = {} :: { number }, -- Moves on when it is freed, so no timer holds it after
	groupFirst = {} :: { number }, -- Its first pair
	groupNext = {} :: { number }, -- Its neighbors among its viewer's groups
	groupPrevious = {} :: { number },
	freeGroups = {} :: { number },

	nowQueue = NowQueue,
	hiddenQueue = HiddenQueue,
	nearQueue = NearQueue,
	visibleQueue = VisibleQueue,
	queues = { NowQueue, HiddenQueue, NearQueue, VisibleQueue } :: { Queue }, -- In the order a slice drains them

	hiddenDue = HiddenDue,
	visibleDue = VisibleDue,
	lyingDue = LyingDue,
	dues = { HiddenDue, VisibleDue, LyingDue } :: { Heap }, -- By the due heap a waiting pair is in

	-- One test's rays, refilled by each
	origins = table.create(PLAYER_RAYS, vector.zero),
	ends = table.create(PLAYER_RAYS, vector.zero),

	-- What verdict memory keeps for each player pair
	kept = {
		sights = {},
		slots = {},
		epochs = {},
		opens = {},
		boxEpochs = {},
		boxes = buffer.create(0),
	} :: Keeps,

	-- Whether each slice's timers, walks and drains stop at its deadline as its tests do, and where the last cut left
	-- them
	whole = { on = false, from = 1, walk = 1, drain = 1, cuts = 0 } :: WholeState,

	-- What start hands in, and the server settings two files read
	started = false,
	space = nil :: World?, -- The server's world, whose casts clear each viewer's eye
	bodies = {} :: { [number]: State }, -- The server's states by slot, read where they stand at each test
	clock = os.clock, -- Seconds, which each slice's deadline and its tests' times are read on
	include = {} :: { Instance }, -- The include list as start found it
	failOpen = 0, -- Seconds a hidden player pair may go untested before an ask sends it
	lyingShare = 0, -- Seconds of each slice its sleeper and body pairs are tested for first

	now = 0, -- The schedule's clock at the last slice, which an ask's fail-open is measured on
	slice = 0, -- The slices run since start
	round = 0, -- The relay's runs that asked about a pair
	ran = true, -- Whether a slice ran since the relay last asked, so its next ask starts a round
	asker = nil :: Viewer?, -- The viewer the relay is asking about, nil once a change means its next ask finds it afresh
	authorization = 0, -- Changes before held mutations can affect any delayed delivery
	geometry = 0, -- One per game edit, independent of optional memory's epoch
	holding = false, -- Whether a relay round is out, so each change waits in held until its release
	answeredAt = -1, -- The slice count the last answers were made at, -1 before any, as a slice can move a bit
	pairTop = 0, -- The highest pair index ever made

	-- Since start, for the server's stats
	tests = 0,
	hiddenResults = 0, -- Tests that left their pair hidden
	failOpens = 0,
	lyingTests = 0, -- Sleepers' and bodies' pair tests since AntiEsp.lying last gave them
	terrainCalls = 0,
	terrainHits = 0,
	terrainFailures = 0,
	rays = 0, -- The rays cast on the engine since AntiEsp.rays last gave them

	-- Since start, for a dev bench's reads: the tests that left a pair hidden by its test before hidden on the near
	-- schedule, and the seconds summed from each one's test before to it
	nearChecks = 0,
	nearSeconds = 0,

	-- A dev window alone keeps each player pair's band at its last test, nil until tested on this schedule
	checkBands = nil :: { [number]: boolean? }?,
	holds = 0, -- Blocked player tests that kept the pair visible during the window

	-- Verdict memory, a dev bench's switch: a player pair's last answer kept while nothing its rays are aimed from has
	-- moved, and the box of the Block part that last blocked it tested ahead of the engine. Each holds only for the
	-- geometry epoch it was found under, which moves on at every change to the include list it hears
	remembering = false,
	epoch = 1,
	keptTests = 0, -- Tests a kept answer settled since start, each counted where it is applied
	boxRays = 0, -- Rays a kept box blocked with no engine ray cast, since start
}

return Store
