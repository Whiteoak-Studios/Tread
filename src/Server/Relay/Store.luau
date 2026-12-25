--[[
    The state the relay front's files share: the views' homes and copies,
    the workers, the bands, the frame caps, the ports, what start and each
    run set, and the helper more than one file calls
--]]

--!strict
--!native
local Command = require(script.Parent.Parent.Parent.Codec.Command)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Fields = require(script.Parent.Parent.Parent.Codec.Fields)
local Pool = require(script.Parent.Parent.RelayWorkers.Pool)
local Turn = require(script.Parent.Turn)
local Types = require(script.Parent.Parent.Config.Types.Relay)
local Wire = require(script.Parent.Wire)

local SLOTS: number = Constants.SLOTS
local SILENT: number = -1 -- A squared range no step falls inside, for a kind the game gives no range

type Bands = Types.Bands
type Caps = Types.Caps
type Copy = Wire.Copy
type Dispatch = Types.Dispatch
type Facts = Types.Facts
type Key = Types.Key
type Keyed = Types.Keyed
type Limits = Command.Limits
type Pool = Pool.Pool
type Ports = Types.Ports
type Totals = Types.Totals
type Viewer = Types.Viewer
type Worker = Types.Worker
type World = Turn.World

local World: World = Turn.world

-- What the keyframes take from start: the declarations' hash, and the shared table's gravity, which a keyframe given
-- none carries
local Keyed: Keyed = { hash = 0, gravity = 0 }

-- For each viewer by its place in the run's list, kept run to run: its home, its place in its worker's list, its
-- target as the run was sent, false for none, that target's home, 0 for the in-process Turn or none, its place among
-- that worker's watchers, whether its watch starts there, and whether it is back from a spectate on its worker
local Dispatch: Dispatch =
	{ homes = {}, places = {}, watched = {}, targets = {}, ordinals = {}, starting = {}, returning = {} }

-- The distance bands and their edges as tiers or Relay.setBands last gave them, and the crowd cap as tiers or
-- Relay.setCrowd did, nil for none, each copied, and as every turn reads them
local Bands: Bands = { given = {}, edges = {}, crowd = nil, tuning = Wire.tuning() }

-- The shared hand-in's facts beside the world: the run's bands, the looks and Invisible marks set since the last
-- hand-in, the held items this run's walk changed, the keys a sink observes, and anti-ESP's kinds and teams, filled at
-- dispatch
local Header: Wire.Shared = {
	run = 0,
	tick = 0,
	elapsed = 0,
	wire = 0,
	tune = Bands.tuning,
	places = 0,
	looks = {},
	lookCount = 0,
	helds = {},
	heldCount = 0,
	observing = false,
	observed = {},
	observedCount = 0,
	kinds = buffer.create(0),
	teams = buffer.create(0),
}

-- The world's facts a keyframe reads, and the same as the last run left them, made at start with workers
local Live: Facts = {
	tick = 0,
	records = World.records,
	helds = World.helds,
	heldLengths = World.heldLengths,
	generations = World.generations,
}
local Frozen: Facts = {
	tick = 0,
	records = buffer.create(0),
	helds = buffer.create(0),
	heldLengths = buffer.create(0),
	generations = buffer.create(0),
}

-- The workers' running totals of the records placed and cut, the bodies gathered and the candidates held outside a
-- crowd cap, summed from their results
local Totals: Totals = { sent = 0, cut = 0, visited = 0, rest = 0 }

-- The frame caps the relay keeps, each set by its seam and nil while off, with the clock they read and anti-ESP's
-- port for a viewer left, the seams' calls so far, and what the run being taken left and measured under the budget it
-- began with. Each key keeps the run it was last left and whether its next turn follows one it missed, and the run
-- keeps its watched targets, the turn viewers in the order the budget takes them, where the next run's rest begin, the
-- worker turns the next run hands in, nil for all, the runs over and under the budget in a row, and the running totals
local Caps: Caps = {
	clock = os.clock,
	passed = nil,
	budget = nil,
	underLoad = nil,
	sets = 0,
	running = nil,
	ranAfter = 0,
	began = 0,
	measured = 0,
	left = 0,
	handed = 0,
	first = math.huge,
	lefts = {},
	away = {},
	guarded = {},
	order = {},
	free = {},
	cursor = 1,
	hand = nil,
	overs = 0,
	unders = 0,
	lowered = false,
	totalLeft = 0,
	totalOver = 0,
	halved = 0,
}

local Store = {
	keyed = Keyed,
	earshot = { SILENT, SILENT, SILENT, SILENT } :: { number }, -- Each footstep kind's squared range, by its code

	-- What each viewer's client was sent and whom it watches, by key, which a watch and a return from one read across
	-- views, so they are kept here and handed to the turns that need them
	heard = {} :: { [Key]: number }, -- The sequence of the newest block its client was sent, its own or a copy
	watching = {} :: { [Key]: Key }, -- The target it last watched, nil while its own view runs

	hosts = {} :: { Worker }, -- Each worker while relay.workers is above 0, kept as a Worker

	-- Each key's id from the first hand-in that names it, never given to another key, and the key each id names. A key
	-- removed keeps its id until the next hand-in, so one handed in again by then keeps the watcher bits its targets'
	-- views hold for it, as Turn keeps them by key until its next sweep
	ids = {} :: { [Key]: number },
	keys = {} :: { [number]: Key },
	leaving = {} :: { [Key]: boolean },

	-- Each view's home, 0 for the in-process Turn or the index of the worker it was made on, set where Turn makes a view
	-- and dropped where Turn drops one. Walking it keeps no order: a key that leaves and comes back can land elsewhere in
	-- the table after a collection, so neither its walk nor Turn's views' is a contract
	homes = {} :: { [Key]: number },
	copies = {} :: { [Key]: Copy }, -- The front's copy of each view a worker hosts, as its last result left it
	revealed = {} :: { [Key]: { [number]: number } }, -- The kinds a reveal gave a copy's slots since its worker ran it
	stale = {} :: { [Key]: boolean }, -- The copies whose worker sends its view whole the next time it runs it

	runViewers = {} :: { Viewer }, -- The viewers the run's round went out for
	dispatch = Dispatch,
	inProcess = {} :: { Viewer }, -- This run's viewers the in-process Turn takes, in the run's order
	bands = Bands,
	header = Header,
	invisibleTouched = buffer.create(SLOTS), -- Every slot a full hand-in must describe, even when cleared
	marked = buffer.create(SLOTS), -- u8: 1 for a slot in the header's looks
	live = Live,
	frozen = Frozen,
	totals = Totals,
	caps = Caps,
	ports = {} :: Ports,

	-- What start sets: whether it ran, the compiled declarations, the limits a record is held to, and the game's
	-- settings the front reads itself: whether records go as changes, the relay ticks a shot near a viewer raises its
	-- shooter's rate for, and the strides steps fall at
	started = false,
	layout = Fields.compile({ command = {}, rules = {}, server = {}, slot = {}, held = {} }),
	limits = { lean = 0, headCone = 0 } :: Limits,
	changes = false,
	shotTicks = 0,
	strideWalk = 0,
	strideSprint = 0,

	run = 0, -- The relay runs so far, which every timing but those in seconds counts in
	runTick = 0, -- The relay tick of this run, or the last, unwrapped, which the timings in seconds count in
	elapsed = 1, -- The relay ticks since the run before, more than 1 after runs a catch-up skipped
	tickWire = 0, -- The relay tick this run's blocks carry, a u16

	-- The workers while relay.workers is above 0, nil otherwise, and whether new views go to them
	workers = nil :: Pool?,
	useWorkers = false,

	-- Whether this run's round is out, and the first target with more watchers than it takes, with that watcher's place
	-- in the list
	out = false,
	overfull = nil :: Key?,
	overfullAt = 0,
}

-- Cuts a kept list back to its first count entries
function Store.trim<T>(list: { T }, count: number)
	for index: number = #list, count + 1, -1 do
		list[index] = nil
	end
end

return Store
