--[[
    The tick loop's shared state, each a field the Tick files read and write
    here: the stage lists, the finishes and per-Heartbeat rings, the loop's
    scalars and clock, and how start and addStage check and build a stage
--]]

--!strict
--!native
local Types = require(script.Parent.Parent.Config.Types.Tick)

-- Whiteoak TODO: the frame times walk back WINDOW_SECONDS of Heartbeats inside this ring, so above 240 Heartbeats a
-- second they span the newest HEARTBEATS_KEPT alone; a ring sized from the Heartbeat rate would hold the whole window,
-- once a server runs that fast
local HEARTBEATS_KEPT: number = 2400 -- Heartbeats the per-Heartbeat ring holds, so a reader once a second misses none
local LABEL_PREFIX: string = "Tread" -- Before each stage's name in its profiler label

-- What a Heartbeat's entry says the loop did in it, each a bit of its flags
local TICKED: number = 1 -- A tick began in it
local HELD: number = 2 -- The tick was held as it ended
local POLLED: number = 4 -- A hold's poll was tried in it
local RELEASED: number = 8 -- A hold ended in it
local DEFERRED: number = 16 -- A deferred tick's rest ran in it

type Heartbeats = Types.Heartbeats
type Latest = Types.Latest
type Poll = Types.Poll
type Ring = Types.Ring
type Run = Types.Run
type Stage = Types.Stage

-- The between stages alone, in order, the pass a Heartbeat that owes no tick runs
local BetweenStages: { Stage } = {}

-- Each poll call that ended a hold, its time and the tick held, made at its full size at start
local Finishes: Ring = { times = {}, ticks = {}, beats = {}, held = 0, head = 0, last = 0 }

-- Each Heartbeat's work, made at its full size, whose count every ring entry takes as its Heartbeat
local Beats: Heartbeats = {
	times = table.create(HEARTBEATS_KEPT, 0),
	flags = table.create(HEARTBEATS_KEPT, 0),
	own = table.create(HEARTBEATS_KEPT, 0),
	deltas = table.create(HEARTBEATS_KEPT, 0),
	held = 0,
	head = 0,
	count = 0,
}

local Store = {
	HEARTBEATS_KEPT = HEARTBEATS_KEPT,
	LABEL_PREFIX = LABEL_PREFIX,
	TICKED = TICKED,
	HELD = HELD,
	POLLED = POLLED,
	RELEASED = RELEASED,
	DEFERRED = DEFERRED,

	-- The stages in the order each tick runs them, replaced whole when one is added so a tick running keeps its list
	stages = {} :: { Stage },
	betweenStages = BetweenStages,
	finishes = Finishes,
	beats = Beats,

	rate = 0, -- Ticks a second, the shared table's rates.simulation
	catchUp = 0, -- The most ticks one Heartbeat may run, the server settings' catchUp
	capacity = 0, -- Times each ring holds, WINDOW_SECONDS of ticks
	pending = 0, -- The ticks owed and not yet run, a fraction of one between frames unless held
	ran = 0, -- The ticks run since start, the newest one's number
	ahead = 0, -- The ticks still to run after the one running, in its Heartbeat's or its release's
	dropped = 0, -- The ticks dropped since start, past the catch-up of a frame or a release
	current = "", -- The stage running, which a failure's warning names, empty while none runs
	started = false,
	holding = false, -- Whether a stage has held the tick and neither Tick.release nor its poll ended it
	deferred = false, -- Whether a deferred tick's rest waits for the next Heartbeat, parked as a hold's is
	parked = nil :: { Stage }?, -- The stage list of the pass a hold or a deferral stopped, nil while none waits
	parkedAt = 0, -- The index in that list of the first stage still to run
	parkedFirst = false, -- Whether that pass runs its between stages
	fresh = false, -- Whether a Heartbeat has come since the between stages last ran
	polling = nil :: Poll?, -- The last hold's poll, nil for a hold with none, tried only while the tick is held
	holder = "", -- The stage that last held the tick, which a poll that throws is reported as
	flags = 0, -- What the Heartbeat running has done so far, as its entry's flags
	splitOn = false, -- Whether a calm tick may defer the stage with an early part, as Tick.useSplit set it
	carried = 0, -- Seconds the waiting rest's early part took, which its stage's one entry for the tick adds
	added = 0, -- Seconds the stages Tick.addStage added have run in the Heartbeat running
	heldLast = false, -- Whether the stage with an early part still held the tick as its last run returned
	calm = 0, -- The calm ticks in a row before the newest one
	lastAlone = false, -- Whether the newest tick ran alone, the one tick of a Heartbeat that ran nothing else
	lastBeat = 0, -- The Heartbeat the newest tick began in

	-- The clock each stage's run and each poll is timed on, and the warning a throw is given, which Tick.start takes
	-- from its own environment, so a stand-in set there reaches every Tick file
	clock = os.clock,
	warn = warn,
}

-- Errors from the caller of the member named when a stage's name, its after or its run is not what it takes
function Store.checkStage(name: string, run: Run, member: string)
	if type(name) ~= "string" or name == "" then
		error(`{member} takes a stage's name as a string, not {name}`, 3)
	elseif type(run) ~= "function" then
		error(`{member} takes the stage {name}'s run as a function, not a {typeof(run)}`, 3)
	end

	for _, stage: Stage in Store.stages do
		if stage.name == name then
			error(`{member} took a second stage named {name}`, 3)
		end
	end
end

-- A stage of Tread's own with an empty ring, which Tick.addStage marks added
function Store.newStage(name: string, run: Run, between: boolean, latest: Latest?, early: Run?): Stage
	return {
		name = name,
		run = run,
		between = between,
		latest = latest,
		early = early,
		added = false,
		label = `{LABEL_PREFIX} {name}`,
		times = table.create(Store.capacity, 0),
		ticks = table.create(Store.capacity, 0),
		beats = table.create(Store.capacity, 0),
		held = 0,
		head = 0,
		last = 0,
	}
end

return Store
