--[[
    The relay's clocks: every section it times in a run's order, each one's
    offset, and the running run's laps with each section's ring
--]]

--!strict
--!native
local Pool = require(script.Parent.Parent.RelayWorkers.Pool)
local Types = require(script.Parent.Parent.Config.Types.Relay)
local Wire = require(script.Parent.Wire)

-- The sections the relay's clocks time past a worker's own: the slowest worker's run and fire, the main thread's at the
-- dispatch and at the finish, its waits, and last the two measured across a worker's clock and the main thread's
local FRONT_CLOCKS: { string } = {
	"run",
	"fire",
	"walk",
	"file",
	"inProcess",
	"answers",
	"shared",
	"own",
	"handIn",
	"flushTick",
	"open",
	"land",
	"asks",
	"sends",
	"deferred",
	"flushFinish",
	"round",
	"waitBeat",
	"delivery",
	"back",
}

-- Every section, an f64 each in this order: a worker's as Wire.CLOCKS lays them out, summed over the workers so the
-- run's turns' parts lead, then the rest
local CLOCKS: { string } = table.move(FRONT_CLOCKS, 1, #FRONT_CLOCKS, #Wire.CLOCKS + 1, table.clone(Wire.CLOCKS))

local CLOCK_AT: { [string]: number } = {} -- Each section's offset in a run's clocks
for index: number, name: string in CLOCKS do
	CLOCK_AT[name] = (index - 1) * 8
end

type Clock = Types.Clock
type ClockRing = Types.ClockRing
type Pool = Pool.Pool

-- With relay.clocks on: the running run's seconds in each section at its offset in CLOCK_AT, each section's ring, the
-- runs a ring holds, whether the laps hold a run the rings don't yet, when the lap being timed began, when the
-- dispatch ended, the newest result's landing, and how many workers' clocks the finish took in
local Clock: Clock = {
	on = false,
	laps = buffer.create(#CLOCKS * 8),
	rings = {},
	capacity = 0,
	pending = false,
	from = 0,
	dispatched = 0,
	landed = 0,
	workers = 0,
}

local Clocks = {
	CLOCKS = CLOCKS,
	CLOCK_AT = CLOCK_AT,
	clock = Clock,
}

-- Adds seconds to the section of the running run's clocks at an offset
local function add(at: number, seconds: number)
	buffer.writef64(Clock.laps, at, buffer.readf64(Clock.laps, at) + seconds)
end

Clocks.add = add

-- Adds the seconds since the lap being timed began to a section of the running run's clocks, and begins the next lap
function Clocks.lap(name: string)
	local now: number = os.clock()
	add(CLOCK_AT[name], now - Clock.from)
	Clock.from = now
end

--[[
    Keeps the run before's clocks in their rings, each over its oldest once
    full, and starts the running run's from 0
--]]

function Clocks.keep()
	if Clock.pending then
		local capacity: number = Clock.capacity

		for index: number, name: string in CLOCKS do
			local ring: ClockRing = Clock.rings[name]
			local took: number = buffer.readf64(Clock.laps, (index - 1) * 8)

			ring.times[ring.head + 1] = took
			ring.head = (ring.head + 1) % capacity
			ring.held = math.min(ring.held + 1, capacity)
			ring.last = took
		end
	end

	buffer.fill(Clock.laps, 0, 0)
	Clock.pending = true
	Clock.landed = 0
	Clock.workers = 0
end

-- Keeps a section of the running run's clocks as the slowest worker's: the first worker's, then any larger
local function slowest(name: string, seconds: number)
	local at: number = CLOCK_AT[name]
	if Clock.workers == 1 or seconds > buffer.readf64(Clock.laps, at) then
		buffer.writef64(Clock.laps, at, seconds)
	end
end

--[[
    Takes one landed worker's clocks into the running run's: its sections
    added to the other workers', and its run, its last fire, its delivery
    and its back kept as the slowest worker's, the last two across its clock
    and the main thread's. A round it ran with no clocks, as a run that
    threw, adds nothing
--]]

function Clocks.clockWorker(pool: Pool, index: number)
	local start: number, finish: number, clocks: buffer?, landed: number, fired: number = pool:times(index)
	if clocks == nil then
		return
	end

	for at: number = 0, Wire.CLOCK_BYTES - 8, 8 do
		add(at, buffer.readf64(clocks, at))
	end

	Clock.workers += 1
	Clock.landed = math.max(Clock.landed, landed)
	slowest("run", finish - start)
	slowest("fire", fired)
	slowest("delivery", start - Clock.dispatched)
	slowest("back", landed - finish)
end

return Clocks
