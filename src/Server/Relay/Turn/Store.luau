--[[
    The state Turn's files share: the world the front fills, the run's steps,
    what start and begin hand in, the changes' cache, the open block's
    recipients, the turns' lists and clocks, and every view
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Parent.Codec.Block)
local Constants = require(script.Parent.Parent.Parent.Parent.Constants)
local Types = require(script.Parent.Parent.Config.Types.Turn)

local SLOTS: number = Constants.SLOTS
local RECORD_BYTES: number = Constants.RECORD_BYTES
local BLOCK_BYTES: number = Constants.MAX_RELAY_BYTES
local FOOTSTEP_BYTES: number = Constants.FOOTSTEP_BYTES
local MAX_LOOK: number = Constants.MAX_LOOK
local MAX_HELD: number = Constants.MAX_HELD
local DEPTH: number = Constants.CHANGE_DEPTH -- Relay runs of records the history keeps, so a baseline is 1 to 31 back

local STEP_START: number = 256 -- The steps one run holds before the front grows their buffers

-- Each part of a turn the relay's clocks time, its place from 0 in the order Wire.CLOCKS names them first
local LAP: { [string]: number } = { head = 0, gather = 1, measure = 2, settle = 3, schedule = 4, place = 5, send = 6 }
local LAPS: number = 7 -- The parts LAP numbers

type Carry = Types.Carry
type Clock = Types.Clock
type Deltas = Types.Deltas
type Key = Types.Key
type Lists = Types.Lists
type OutOfView = Types.OutOfView
type Past = Types.Past
type Ports = Types.Ports
type Radii = Types.Radii
type Steps = Types.Steps
type Tuning = Types.Tuning
type View = Types.View
type World = Types.World

-- Each kind's code, its place in Block's list from 0, which a reveal and a keyframe carry
local KIND_CODES: { [string]: number } = {}
for index: number, kind: Block.Kind in Block.KINDS do
	KIND_CODES[kind] = index - 1
end

-- The radii as start finds them, which share one table with the grid that finds the bodies inside them
local Radii: Radii = {
	enter = 0,
	leave = 0,
	sleepers = 0,
	npcs = 0,
	grid = {
		cells = {},
		following = buffer.create(SLOTS * 2),
		columns = buffer.create(SLOTS * 2),
		rows = buffer.create(SLOTS * 2),
		orders = buffer.create(SLOTS * 2),
		walk = buffer.create((SLOTS + 1) * 2),
		positions = table.create(SLOTS, vector.zero),
		count = 0,
		visits = {},
		visited = 0,
	},
}

local Clock: Clock = { on = false, laps = buffer.create(LAPS * 8), from = 0 }

-- The world's buffers, each named here for the world's table, from which each file binds those it reads
local Present: buffer = buffer.create(SLOTS * 4)
local Since: buffer = buffer.create(SLOTS * 4)
local Generations: buffer = buffer.create(SLOTS)
local Kinds: buffer = buffer.create(SLOTS)
local Unparked: buffer = buffer.create(SLOTS * 4)
local Facings: buffer = buffer.create(SLOTS * 8)
local Records: buffer = buffer.create(SLOTS * RECORD_BYTES)
local Changed: buffer = buffer.create(SLOTS * 4)
local Looks: buffer = buffer.create(SLOTS * MAX_LOOK)
local LookLengths: buffer = buffer.create(SLOTS)
local LookVersions: buffer = buffer.create(SLOTS * 2)
local LookLives: buffer = buffer.create(SLOTS)
local Helds: buffer = buffer.create(SLOTS * MAX_HELD)
local HeldLengths: buffer = buffer.create(SLOTS)
local HeldVersions: buffer = buffer.create(SLOTS * 2)
local Invisible: buffer = buffer.create(SLOTS)

local Steps: Steps = {
	count = 0,
	carried = 0,
	capacity = STEP_START,
	slots = buffer.create(STEP_START * 2),
	kinds = buffer.create(STEP_START),
	places = {},
	data = buffer.create(STEP_START * FOOTSTEP_BYTES),
}

local Carry: Carry = {
	count = 0,
	capacity = 0,
	slots = buffer.create(0),
	kinds = buffer.create(0),
	lives = buffer.create(0),
	bodies = buffer.create(0),
	places = {},
	data = buffer.create(0),
	marks = buffer.create(SLOTS),
	hushed = 0,
	filed = 0,
}

local World: World = {
	present = Present,
	since = Since,
	generations = Generations,
	kinds = Kinds,
	unparked = Unparked,
	facings = Facings,
	positions = Radii.grid.positions,
	walk = Radii.grid.walk,
	records = Records,
	changed = Changed,
	history = buffer.create(0), -- About 2 MiB made at start, only while records go as changes
	looks = Looks,
	lookLengths = LookLengths,
	lookVersions = LookVersions,
	lookLives = LookLives,
	helds = Helds,
	heldLengths = HeldLengths,
	heldVersions = HeldVersions,
	invisible = Invisible,
	steps = Steps,
}

local Deltas: Deltas = {
	on = false,
	runs = buffer.create(DEPTH * 4),
	ticks = buffer.create(DEPTH * 2),
	encoded = buffer.create(0),
	stamps = buffer.create(0),
	lengths = buffer.create(0),
	bases = buffer.create(SLOTS),
	tapped = Block.new(),
}

local Past: Past = {
	on = false,
	delayMin = 0,
	delayMax = 0,
	span = 0,
	data = buffer.create(BLOCK_BYTES),
	filled = 0,
}

local Lists: Lists = {
	hides = {},
	reveals = {},
	restyles = {},
	floors = {},
	fills = {},
	rest = {},
	priorities = buffer.create(SLOTS * 8),
}

local Store = {
	LAP = LAP,
	KIND_CODES = KIND_CODES,

	world = World,
	steps = Steps,
	carry = Carry,
	deltas = Deltas,
	past = Past,
	clock = Clock,
	lists = Lists,

	-- The block being filled for the viewer whose turn it is, and who it goes to: the viewer, then each moderator
	-- watching it, with the mask of their bits, and the moderators alone, whom its withheld block goes to
	out = Block.new(),
	recipients = {} :: { Key },
	recipientCount = 0,
	recipientMask = 0,
	watchers = {} :: { Key },
	copied = false, -- Whether its turn has opened a block yet this run

	views = {} :: { [Key]: View },
	watched = {} :: { View }, -- Every view with a watcher

	-- What start hands in, each set before the front lets any turn run: the ports, and the game's settings as a turn
	-- reads them but the radii each viewer's own render distance caps, which radii holds
	ports = {} :: Ports,
	relayRate = 0,
	stillTicks = 0,
	radii = Radii,
	weightNear = 0,
	weightFar = 0,
	weightShooter = 0,
	weightCone = 0,
	shotRate = 0,
	soft = 0,
	hard = 0,
	npcNearSquared = 0,
	npcFarRate = 0,
	earshot = {} :: { number }, -- Each footstep kind's squared range
	outOfViewRate = nil :: OutOfView?, -- Nil while the game gives none, so no player is held to it

	-- The radii of the viewer whose turn it is, squared, from its render distance, found once a turn
	enterSquared = 0,
	leaveSquared = 0,
	sleeperSquared = 0,
	npcRangeSquared = 0,

	-- What begin hands in
	run = 0, -- The relay runs so far, which every timing but those in seconds counts in
	runTick = 0, -- The relay tick of this run, or the last, unwrapped, which the timings in seconds count in
	elapsed = 1, -- The relay ticks since the run before, more than 1 after runs a catch-up skipped
	tickWire = 0, -- The relay tick this run's blocks carry, a u16
	tune = {
		bands = 0,
		flags = 0,
		crowdSize = 0,
		crowdRate = 0,
		crowdFloor = 0,
		aims = {},
		floors = {},
		enters = {},
		leaves = {},
	} :: Tuning, -- This run's bands, set by each begin
}

return Store
