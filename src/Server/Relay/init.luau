--[[
    The relay: each run's walk of the live states into the world a viewer's
    turn reads, every watch and turn in viewer order, in Turn or on the Actor
    workers relay.workers makes, and the members the server handle calls
--]]

--!strict
--!native
local Budget = require(script.Budget)
local Clocks = require(script.Clocks)
local Config = require(script.Parent.Parent.Config)
local Landing = require(script.Landing)
local Merge = require(script.Parent.Parent.Functions.Merge)
local Pool = require(script.Parent.RelayWorkers.Pool)
local Queries = require(script.Queries)
local Run = require(script.Run)
local Seams = require(script.Seams)
local Start = require(script.Start)
local Store = require(script.Store)
local Turn = require(script.Turn)
local Types = require(script.Parent.Config.Types.Relay)

local CLOCKS: { string } = Clocks.CLOCKS -- Every section the relay's clocks time, in their order
local CLOCK_AT: { [string]: number } = Clocks.CLOCK_AT -- Each section's offset in a run's clocks

type Band = Config.Band
type Bands = Types.Bands
type Caps = Types.Caps
type Clock = Types.Clock
type Crowd = Config.Crowd
type Edge = Config.Edge
type Key = Types.Key
type Pool = Pool.Pool
type Totals = Types.Totals
type UnderLoad = Config.UnderLoad
type Worker = Types.Worker

-- The types callers name through the relay, which its types file holds
export type Settings = Types.Settings
export type Viewer = Types.Viewer
export type ClockRing = Types.ClockRing

local Hosts: { Worker } = Store.hosts
local Homes: { [Key]: number } = Store.homes
local Bands: Bands = Store.bands
local Totals: Totals = Store.totals
local Caps: Caps = Store.caps
local Clock: Clock = Clocks.clock

local add: (at: number, seconds: number) -> () = Clocks.add
local tune: (bands: { Band }, edges: { Edge }) -> () = Budget.tune
local lowerFar: () -> () = Budget.lowerFar
local tuneCrowd: (crowd: Crowd?) -> () = Budget.tuneCrowd

-- The sections the relay's clocks time, in their order, which a dev run's lines print them in
local Relay = {
	CLOCKS = CLOCKS,
}

--[[
    Sets where the views made from now on go: to the ready workers while on
    and to the in-process Turn while off, for a dev arm that switches modes
    between loads. A view made before stays where it is
--]]

function Relay.useWorkers(on: boolean)
	if type(on) ~= "boolean" then
		error(`Relay.useWorkers takes true or false, not {on}`, 2)
	elseif not Store.workers then
		error("Relay.useWorkers needs the workers that relay.workers above 0 makes", 2)
	end

	Store.useWorkers = on
end

--[[
    Where the views are, for a dev run's lines: how many the in-process Turn
    holds, how many each worker does in a list of their own, empty with no
    workers, and how many of the workers are ready
--]]

function Relay.homes(): (number, { number }, number)
	local inProcess: number = 0
	for _, home: number in Homes do
		if home == 0 then
			inProcess += 1
		end
	end

	local views: { number } = {}
	local ready: number = 0
	local pool: Pool? = Store.workers

	for index: number, host: Worker in Hosts do
		views[index] = host.views
		if pool and pool:isReady(index) then
			ready += 1
		end
	end

	return inProcess, views, ready
end

--[[
    Sets the distance bands and their edges every turn reads from the next
    run on, in process and on every worker alike, refused as the server's
    check refuses tiers.bands and tiers.edges, for a dev run that compares
    two sets of bands on one server. A pair standing inside an edge's slack
    when the edges change keeps the side its stored count of edges gives it
    until it leaves the slack. While the far rate under load holds the
    farthest band lowered, the new farthest band is lowered in its place
--]]

function Relay.setBands(bands: { Band }, edges: { Edge })
	if not Store.started then
		error("Relay.setBands ran before Relay.start", 2)
	end

	Config.bands(bands, edges)
	tune(bands, edges)
	lowerFar()
end

-- The bands and edges every turn reads, as tiers or Relay.setBands last gave them, each in new lists
function Relay.bands(): ({ Band }, { Edge })
	local bands: { Band } = {}
	for index: number, band: Band in Bands.given do
		bands[index] = { aim = band.aim, floor = band.floor }
	end

	local edges: { Edge } = {}
	for index: number, edge: Edge in Bands.edges do
		edges[index] = { enter = edge.enter, leave = edge.leave }
	end

	return bands, edges
end

--[[
    Sets the crowd cap every turn reads from the next run on, in process
    and on every worker alike, nil for none, refused as the server's check
    refuses tiers.crowd, for a dev run that compares a server with the cap
    and without it
--]]

function Relay.setCrowd(crowd: Crowd?)
	if not Store.started then
		error("Relay.setCrowd ran before Relay.start", 2)
	end

	if crowd ~= nil then
		Config.crowd(crowd)
	end

	tuneCrowd(crowd)
end

-- The crowd cap every turn reads, as tiers or Relay.setCrowd last gave it, in a new table, nil for none
function Relay.crowd(): Crowd?
	local crowd: Crowd? = Bands.crowd
	if crowd == nil then
		return nil
	end

	return { size = crowd.size, rate = crowd.rate, floor = crowd.floor }
end

-- Starts the far rate under load's count of runs in a row afresh, with the farthest band as given, and counts the
-- seam's call, so a round out at the call is neither measured nor judged
local function recount()
	Caps.sets += 1
	Caps.overs = 0
	Caps.unders = 0
	Caps.lowered = false
	lowerFar()
end

--[[
    Sets relay.budget from the next run on, the seconds of its own work on
    the server's thread a run may take before the viewers left wait for
    the next, or turns it off with nil. Refused unless a finite number of 0
    or more, and nil refused while the far rate under load is set, as the
    server's check refuses tiers.underLoad without relay.budget. A round
    out at the call still leaves the viewers its run left, but is neither
    measured nor judged. The next run hands every worker turn in, unless
    the budget is 0, which every run reaches, and the far rate under load
    counts afresh
--]]

function Relay.setBudget(seconds: number?)
	if not Store.started then
		error("Relay.setBudget ran before Relay.start", 2)
	elseif seconds ~= nil and (type(seconds) ~= "number" or not (seconds >= 0 and seconds < math.huge)) then
		error(`Relay.setBudget takes seconds as a finite number of 0 or more, or nil for none, not {seconds}`, 2)
	elseif seconds == nil and Caps.underLoad ~= nil then
		error("Relay.setBudget takes nil only once Relay.setUnderLoad(nil) has turned the far rate under load off", 2)
	end

	-- Every run reaches a budget of 0, the next one among them
	Caps.budget = seconds
	Caps.hand = seconds == 0 and 0 or nil
	recount()
end

-- The seconds relay.budget is set to, nil while it is off
function Relay.budget(): number?
	return Caps.budget
end

--[[
    Sets the far rate under load from the next run on, the relay runs in a
    row over relay.budget that lower the farthest band and in a row under
    it that put it back and what its aim and floor are multiplied by, or
    turns it off with nil, refused as the server's check refuses
    tiers.underLoad, and with no relay budget set. Its count of runs in a
    row starts afresh, with the farthest band as given, and a round out at
    the call is neither measured nor judged
--]]

function Relay.setUnderLoad(underLoad: UnderLoad?)
	if not Store.started then
		error("Relay.setUnderLoad ran before Relay.start", 2)
	end

	if underLoad ~= nil then
		if Caps.budget == nil then
			error("Relay.setUnderLoad takes the far rate under load only once Relay.setBudget has set a budget", 2)
		end

		Config.underLoad(underLoad)
		Caps.underLoad = { runs = underLoad.runs, scale = underLoad.scale }
	else
		Caps.underLoad = nil
	end

	recount()
end

-- The far rate under load as Relay.setUnderLoad last set it, in a new table, nil while it is off
function Relay.underLoad(): UnderLoad?
	local underLoad: UnderLoad? = Caps.underLoad
	if underLoad == nil then
		return nil
	end

	return { runs = underLoad.runs, scale = underLoad.scale }
end

-- Runs begun since start and whether the newest still has turns out on the workers
function Relay.runs(): (number, boolean)
	return Store.run, Store.out
end

--[[
    The running totals since start of the records the band ticks placed in
    a viewer's blocks, of those the viewer's room left out, of the bodies
    the viewers' turns gathered to measure, and of the candidates the turns
    held outside their viewer's crowd cap, in process and on the workers, as
    of the last round brought in
--]]

function Relay.counts(): (number, number, number, number)
	local sent: number, cut: number, visited: number, rest: number = Turn.counts()

	return sent + Totals.sent, cut + Totals.cut, visited + Totals.visited, rest + Totals.rest
end

--[[
    The frame caps' running totals since start: the viewer turns
    relay.budget left, the runs judged over it, and the runs taken with the
    far rate under load holding the farthest band lowered
--]]

function Relay.caps(): (number, number, number)
	return Caps.totalLeft, Caps.totalOver, Caps.halved
end

--[[
    With relay.clocks on, each section's ring of the runs before the one
    running, by the section's name, as CLOCKS lists them; empty while the
    clocks are off. The rings are the relay's own, which each run rewrites
--]]

function Relay.clocks(): { [string]: ClockRing }
	return Clock.rings
end

--[[
    Adds a time the server handle measured to a section of the running
    run's clocks, in seconds: flushTick, the relay stage's flush, and
    flushFinish, its finish's. Errors on a name that is no section
--]]

function Relay.clocked(name: string, seconds: number)
	local at: number? = CLOCK_AT[name]
	if at == nil then
		error(`Relay.clocked takes one of the relay's clock sections, not {name}`, 2)
	end

	add(at, seconds)
end

-- Every function a part lists is defined with its signature, and every function a file defines is listed
local _: Types.Own, _: Types.Start, _: Types.Run, _: Types.Landing, _: Types.Seams, _: Types.Queries =
	Relay, Start, Run, Landing, Seams, Queries
local _: typeof(Relay), _: typeof(Start), _: typeof(Run), _: typeof(Landing), _: typeof(Seams), _: typeof(Queries) =
	Relay :: Types.Own,
	Start :: Types.Start,
	Run :: Types.Run,
	Landing :: Types.Landing,
	Seams :: Types.Seams,
	Queries :: Types.Queries

-- Each sibling's functions join the module's table, and a name defined twice stops the load
Merge(Relay, { Start, Run, Landing, Seams, Queries }, "Relay")

return Relay :: Types.Relay
