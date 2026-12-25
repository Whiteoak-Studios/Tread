--[[
    The relay's bands and frame caps: the bands every turn reads, worked out
    from those given, and the budget's order of a run's turns, the turns it
    leaves to the next run, and its judge of each run
--]]

--!strict
--!native
local Config = require(script.Parent.Parent.Parent.Config)
local Store = require(script.Parent.Store)
local Turn = require(script.Parent.Turn)
local Types = require(script.Parent.Parent.Config.Types.Relay)

-- relay.budget leaves a viewer at most one run in this many, and in a run at most one in this many of a mode's turn
-- viewers, rounded down
local LEFT_EVERY: number = 4

type Band = Config.Band
type Bands = Types.Bands
type Caps = Types.Caps
type Crowd = Config.Crowd
type Edge = Config.Edge
type Key = Types.Key
type Passed = Types.Passed
type UnderLoad = Config.UnderLoad
type View = Turn.View
type Viewer = Types.Viewer

local Heard: { [Key]: number } = Store.heard
local Watching: { [Key]: Key } = Store.watching
local Homes: { [Key]: number } = Store.homes
local Bands: Bands = Store.bands
local Caps: Caps = Store.caps

local trim: <T>(list: { T }, count: number) -> () = Store.trim

local Budget = {}

--[[
    Keeps distance bands and their edges, each copied, and works them out
    in place into the bands every turn reads: each band's aim and floor, and
    each edge's radii squared, the crowd cap's fields left as they are
--]]

function Budget.tune(bands: { Band }, edges: { Edge })
	local tuning: Turn.Tuning = Bands.tuning
	local count: number = #bands
	tuning.bands = count

	for index: number, band: Band in bands do
		Bands.given[index] = { aim = band.aim, floor = band.floor }
		tuning.aims[index] = band.aim
		tuning.floors[index] = band.floor
	end

	for index: number, edge: Edge in edges do
		Bands.edges[index] = { enter = edge.enter, leave = edge.leave }
		tuning.enters[index] = edge.enter ^ 2
		tuning.leaves[index] = edge.leave ^ 2
	end

	trim(Bands.given, count)
	trim(tuning.aims, count)
	trim(tuning.floors, count)
	trim(Bands.edges, #edges)
	trim(tuning.enters, #edges)
	trim(tuning.leaves, #edges)
end

-- Puts the farthest band's aim and floor in the bands every turn reads as given, or times tiers.underLoad.scale while
-- the far rate under load holds it lowered. With one band there is none farther to lower
local function lowerFar()
	local tuning: Turn.Tuning = Bands.tuning
	local count: number = tuning.bands
	if count < 2 then
		return
	end

	local scale: number = 1
	local underLoad: UnderLoad? = Caps.underLoad
	if Caps.lowered and underLoad then
		scale = underLoad.scale
	end

	local band: Band = Bands.given[count]
	tuning.aims[count] = band.aim * scale
	tuning.floors[count] = band.floor * scale
end

Budget.lowerFar = lowerFar

-- Keeps a crowd cap, copied, or none, and puts it in the bands every turn reads, its size 0 for none
function Budget.tuneCrowd(crowd: Crowd?)
	local tuning: Turn.Tuning = Bands.tuning

	if crowd then
		Bands.crowd = { size = crowd.size, rate = crowd.rate, floor = crowd.floor }
		tuning.crowdSize = crowd.size
		tuning.crowdRate = crowd.rate
		tuning.crowdFloor = crowd.floor
	else
		Bands.crowd = nil
		tuning.crowdSize = 0
		tuning.crowdRate = 0
		tuning.crowdFloor = 0
	end
end

--[[
    Puts the places from 1 of the run's turn viewers homed in process, or
    on the workers, in the order the budget takes them: those it left in
    one of its last LEFT_EVERY - 1 runs, whose turns it forces, first in the
    list's order, then the rest from the cursor round, each marked free when
    the budget may leave it. Gives how many there are and how many are free;
    a run leaves at most a LEFT_EVERY'th of the first, rounded down
--]]

local function rank(viewers: { Viewer }, onWorkers: boolean): (number, number)
	local order: { number } = Caps.order
	local free: { boolean } = Caps.free
	local count: number = #viewers
	local placed: number, total: number, frees: number = 0, 0, 0
	local forcedFrom: number = Store.run - LEFT_EVERY -- A viewer left after this run is forced

	for index: number, viewer: Viewer in viewers do
		local at: number? = Caps.lefts[viewer.key]
		if viewer.target == nil and (Homes[viewer.key] ~= 0) == onWorkers then
			total += 1
			if at ~= nil and at > forcedFrom then
				placed += 1
				order[placed] = index
				free[placed] = false
			end
		end
	end

	for step: number = 0, count - 1 do
		local index: number = (Caps.cursor - 1 + step) % count + 1
		local viewer: Viewer = viewers[index]
		local key: Key = viewer.key
		local at: number? = Caps.lefts[key]
		local forced: boolean = at ~= nil and at > forcedFrom
		if viewer.target == nil and (Homes[key] ~= 0) == onWorkers and not forced then
			-- None a viewer this run watches, whose watchers need its turn, and none back from a spectate
			local leavable: boolean = Caps.guarded[key] == nil and Watching[key] == nil
			placed += 1
			order[placed] = index
			free[placed] = leavable
			if leavable then
				frees += 1
			end
		end
	end

	trim(order, placed)
	trim(free, placed)

	return total, frees
end

-- Leaves a viewer's turn to the next run, where it goes first, marked as following a missed one: its credit counts
-- every relay tick since its last turn, held to Turn's most, and it can hear this run's footsteps a run late, an
-- enemy's not marked Invisible in it, as a Parked one is, while still culled from it in the same life and kind, in
-- earshot of where it then stands, and for a view on a worker only if the worker took this run
local function leave(viewer: Viewer, index: number, count: number, run: number)
	local key: Key = viewer.key
	Caps.lefts[key] = run
	Caps.left += 1
	Caps.totalLeft += 1
	Caps.first = math.min(Caps.first, (index - Caps.cursor) % count)
end

--[[
    Picks the run's worker turns its budget hands in, each it forces or may
    not leave and as many of the rest as the last measure allows, but never
    fewer than all less a LEFT_EVERY'th of them, rounded down, before any
    hand-in is written, and leaves the others, the last in its order, whom
    the finish passes to anti-ESP in the turns' place
--]]

function Budget.choose(viewers: { Viewer })
	local total: number, frees: number = rank(viewers, true)
	local hand: number = Caps.hand or total
	local allowed: number = math.min(total // LEFT_EVERY, math.max(total - hand, 0), frees)
	local remaining: number = frees
	local count: number = #viewers
	local run: number = Store.run

	table.clear(Caps.away)
	for place: number, index: number in Caps.order do
		local viewer: Viewer = viewers[index]
		if Caps.free[place] then
			if remaining <= allowed then
				Caps.away[viewer.key] = true
				leave(viewer, index, count, run)
			end

			remaining -= 1
		end
	end

	Caps.handed = total - allowed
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
    The in-process turns under a budget: those it forces, then the rest from
    the cursor, each that may be left first reading whether the run has
    reached its budget. Once it has, the last of them in that order, up to a
    LEFT_EVERY'th of the in-process turns, are left, each passed to
    anti-ESP in its turn's place with the slots its view tracks, so the
    pairs its last turn asked about stay asked
--]]

function Budget.budgetedTurns(viewers: { Viewer }, budget: number)
	local total: number, frees: number = rank(viewers, false)
	local allowed: number = math.min(total // LEFT_EVERY, frees)
	local remaining: number = frees
	local reached: boolean = false
	local count: number = #viewers
	local run: number = Store.run

	for place: number, index: number in Caps.order do
		local viewer: Viewer = viewers[index]
		local away: boolean = false

		if allowed > 0 and Caps.free[place] then
			if not reached then
				reached = Caps.clock() - Caps.began >= budget
			end

			away = reached and remaining <= allowed
			remaining -= 1
		end

		if away then
			local view: View? = Turn.view(viewer.key)
			if view == nil then
				error("A relay viewer in process was left with no view after Turn.ready")
			end

			leave(viewer, index, count, run)

			local passed: Passed? = Caps.passed
			if passed then
				passed(viewer, view.tracked, #view.tracked)
			end
		else
			turnAt(viewer, run)
		end
	end
end

--[[
    Counts a run the budget it began under judged, over when the budget
    left a viewer in it or its measure passed the budget, into the runs over
    and under in a row, which lower the farthest band once tiers.underLoad's
    runs in a row are over and put it back once as many in a row are under
--]]

function Budget.judge(over: boolean)
	if over then
		Caps.totalOver += 1
		Caps.overs += 1
		Caps.unders = 0
	else
		Caps.unders += 1
		Caps.overs = 0
	end

	local underLoad: UnderLoad? = Caps.underLoad
	if underLoad == nil then
		return
	end

	if not Caps.lowered and Caps.overs >= underLoad.runs then
		Caps.lowered = true
		lowerFar()
	elseif Caps.lowered and Caps.unders >= underLoad.runs then
		Caps.lowered = false
		lowerFar()
	end
end

return Budget
