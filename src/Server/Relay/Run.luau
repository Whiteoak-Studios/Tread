--[[
    One relay tick: the walk of the live states, every view homed, each
    watch and in-process turn in viewer order or the budget's, and the
    round handed to the workers
--]]

--!strict
--!native
local Authorization = require(script.Parent.Authorization)
local Budget = require(script.Parent.Budget)
local Clocks = require(script.Parent.Clocks)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Encode = require(script.Parent.Encode)
local HandIns = require(script.Parent.HandIns)
local Pool = require(script.Parent.Parent.RelayWorkers.Pool)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Turn = require(script.Parent.Turn)
local Types = require(script.Parent.Parent.Config.Types.Relay)
local Views = require(script.Parent.Views)
local Wire = require(script.Parent.Wire)

local MAX_WATCHERS: number = Constants.MAX_WATCHERS
local WRAP: number = Constants.U16_VALUES -- The values a u16 wire number wraps through

type Bands = Types.Bands
type Caps = Types.Caps
type Clock = Types.Clock
type Command = State.Command
type Copy = Wire.Copy
type Dispatch = Types.Dispatch
type Facts = Types.Facts
type Key = Types.Key
type Platforms = Types.Platforms
type Pool = Pool.Pool
type State = State.State
type Steps = Turn.Steps
type Viewer = Types.Viewer
type Worker = Types.Worker
type World = Turn.World

local World: World = Turn.world
local Records: buffer = World.records
local Helds: buffer = World.helds
local HeldLengths: buffer = World.heldLengths
local Generations: buffer = World.generations
local Steps: Steps = World.steps
local Heard: { [Key]: number } = Store.heard
local Watching: { [Key]: Key } = Store.watching
local Hosts: { Worker } = Store.hosts
local Homes: { [Key]: number } = Store.homes
local Copies: { [Key]: Copy } = Store.copies
local Dispatch: Dispatch = Store.dispatch
local InProcess: { Viewer } = Store.inProcess
local Bands: Bands = Store.bands
local Header: Wire.Shared = Store.header
local Marked: buffer = Store.marked
local Live: Facts = Store.live
local Frozen: Facts = Store.frozen
local Caps: Caps = Store.caps
local Clock: Clock = Clocks.clock

local add: (at: number, seconds: number) -> () = Clocks.add
local lap: (name: string) -> () = Clocks.lap
local keep: () -> () = Clocks.keep
local choose: (viewers: { Viewer }) -> () = Budget.choose
local budgetedTurns: (viewers: { Viewer }, budget: number) -> () = Budget.budgetedTurns
local judge: (over: boolean) -> () = Budget.judge
local split: (viewers: { Viewer }) -> boolean = Views.split
local dispatch: (pool: Pool, viewers: { Viewer }) -> () = HandIns.dispatch

local Run = {}

--[[
    Homes a key's view the first time Turn would make it: on the ready
    worker with the fewest views, the lowest on ties, while the workers are
    on, and in the in-process Turn otherwise. A view never moves
--]]

local function made(key: Key)
	if Homes[key] ~= nil then
		return
	end

	local home: number = 0
	local pool: Pool? = Store.workers
	if pool and Store.useWorkers then
		for index: number, host: Worker in Hosts do
			if pool:isReady(index) and (home == 0 or host.views < Hosts[home].views) then
				home = index
			end
		end
	end

	Homes[key] = home
	if home ~= 0 then
		Hosts[home].views += 1
		Copies[key] = Wire.copy()
	end
end

-- Keeps what a keyframe reads of the world as the last run left it, before this run's walk writes over it
local function freeze()
	Frozen.tick = Store.tickWire
	buffer.copy(Frozen.records, 0, Records)
	buffer.copy(Frozen.helds, 0, Helds)
	buffer.copy(Frozen.heldLengths, 0, HeldLengths)
	buffer.copy(Frozen.generations, 0, Generations)
end

-- An in-process viewer's turn, one back from a spectate going on past what its client was sent, and one the run
-- before left marked as following a missed one
local function turnAt(viewer: Viewer, run: number)
	local key: Key = viewer.key
	local back: number? = nil
	if Watching[key] ~= nil then
		back = Heard[key] or 0
		Watching[key] = nil
	end

	Turn.turn(viewer, back, Caps.lefts[key] == run - 1)
end

--[[
    One relay tick: encodes each live body's record and footsteps once, a
    rider's in its platform's space where platforms holds that platform's
    place at the tick, and files the body by where it stands, then gives
    each viewer with no target its blocks, copied to the viewers watching
    it. states holds the server's live bodies by slot, and commands the
    command each last stepped, whose pitch and head offset its record
    carries. A target handed more watchers than it takes errors, naming
    it, once every viewer has had its turn, and a tick, unwrapped, no later
    than the last run's is refused. With workers, their turns go out in a
    round Relay.finish brings in, and no run starts while one is out. With
    relay.clocks on, the run before's clocks go into their rings first.
    Under relay.budget the viewers it left in its last runs go first, and
    those it leaves this run, at most a quarter of each mode's, wait for
    the next, where each can hear this run's footsteps a run late: an
    enemy's not marked Invisible in it, as a Parked one is, while still
    culled from it in the same life and kind, in earshot of where it then
    stands, and for a view on a worker only if the worker took this run
--]]

function Run.run(
	tick: number,
	viewers: { Viewer },
	states: { [number]: State },
	commands: { [number]: Command },
	platforms: Platforms?
)
	if not Store.started then
		error("Relay.run ran before Relay.start", 2)
	elseif Store.out then
		error("Relay.run ran while the last run's round was still out, before Relay.finish or Relay.drop", 2)
	elseif not (tick > Store.runTick) then
		error(`Relay.run takes a relay tick after the last run's {Store.runTick}, not {tick}`, 2)
	end

	-- The budget the run begins under is the one its finish judges it by, so long as no seam is called meanwhile. A
	-- run before that left a viewer has its footsteps kept for that viewer's next turn, which is this run's
	local budget: number? = Caps.budget
	local carry: boolean = Caps.left > 0
	Caps.running = budget
	Caps.ranAfter = Caps.sets
	Caps.left = 0
	if budget ~= nil then
		Caps.began = Caps.clock()
		Caps.first = math.huge
	end

	if Caps.lowered and Bands.tuning.bands > 1 then
		Caps.halved += 1
	end

	local clocked: boolean = Clock.on
	if clocked then
		keep()
		Clock.from = os.clock()
	end

	local pool: Pool? = Store.workers
	if pool then
		freeze()
		Authorization.capture(states, viewers)
	end

	Store.run += 1
	Store.elapsed = tick - Store.runTick
	Store.runTick = tick
	Store.tickWire = tick % WRAP
	Live.tick = Store.tickWire
	Header.heldCount = 0
	Store.overfull = nil
	Turn.begin(Store.run, Store.runTick, Store.elapsed, Store.tickWire, Bands.tuning, carry)
	Steps.count = 0

	local order: number = Encode.bodies(states, commands, platforms)

	if clocked then
		lap("walk")
	end

	Turn.file(order)
	Header.places = order

	if clocked then
		lap("file")
	end

	-- Every view homed where Turn makes it, in the list's order, among the workers ready now
	if pool then
		pool:ready()
	end

	for _, viewer: Viewer in viewers do
		made(viewer.key)
	end

	-- Under a budget, the targets watched this run are never left, and the worker turns it leaves go to no worker
	if budget ~= nil then
		table.clear(Caps.guarded)
		for _, viewer: Viewer in viewers do
			local target: Key? = viewer.target
			if target ~= nil then
				Caps.guarded[target] = true
			end
		end

		Caps.handed = 0
		if pool then
			choose(viewers)
		end
	end

	local dispatched: boolean = split(viewers)
	Turn.ready(InProcess)

	-- Each watcher of an in-process view joins its target's recipients, its target's blocks numbered past the newest
	-- its client was sent elsewhere the run its watch starts
	for index: number, viewer: Viewer in viewers do
		local target: Key? = viewer.target
		if target ~= nil and Dispatch.targets[index] == 0 then
			local key: Key = viewer.key
			local starting: boolean = Watching[key] ~= target
			local latest: number = 0
			if starting then
				latest = Heard[key] or 0
			end

			local watched: boolean? = Turn.watch(viewer, target, latest)
			if watched == false then
				if Store.overfull == nil then
					Store.overfull = target
					Store.overfullAt = index
				end
			elseif watched and starting then
				Watching[key] = target
			end
		end
	end

	-- Each in-process viewer with no target takes its turn in the list's order, or under a budget in the budget's,
	-- and the next run's rest begin at the first it left
	if budget == nil then
		local run: number = Store.run
		for index: number, viewer: Viewer in viewers do
			if viewer.target == nil and Dispatch.homes[index] == 0 then
				turnAt(viewer, run)
			end
		end
	else
		budgetedTurns(viewers, budget)

		if Caps.first ~= math.huge then
			Caps.cursor = (Caps.cursor - 1 + Caps.first) % #viewers + 1
		end
	end

	-- The in-process turns' parts join the workers' at the front of the run's clocks
	if clocked then
		local turns: buffer = Turn.clocks()
		for at: number = 0, buffer.len(turns) - 8, 8 do
			add(at, buffer.readf64(turns, at))
		end

		lap("inProcess")
	end

	-- The run's own seconds under a budget, which a round out adds its finish's to before the run is judged
	if pool and dispatched then
		dispatch(pool, viewers)
		if budget ~= nil then
			Caps.measured = Caps.clock() - Caps.began
		end

		return
	end

	-- A run no worker takes leaves every worker behind, so its next hand-in carries every mark anyway
	if pool then
		buffer.fill(Marked, 0, 0)
		Header.lookCount = 0
	end

	if budget ~= nil then
		judge(Caps.left > 0 or Caps.clock() - Caps.began > budget)
	end

	local overfull: Key? = Store.overfull
	if overfull ~= nil then
		Store.overfull = nil
		error(`{overfull.Name} has more than the {MAX_WATCHERS} watchers one target takes`, 2)
	end
end

return Run
