--[[
    Anti-ESP: which characters each viewer may be sent, tested with rays
    from its cleared eye on the schedules the server settings give, a slice
    at a time inside a budget
--]]

--!strict
--!native
local Asks = require(script.Asks)
local Casts = require(script.Casts)
local Changes = require(script.Changes)
local Config = require(script.Parent.Parent.Config)
local Constants = require(script.Parent.Parent.Constants)
local Memory = require(script.Memory)
local Merge = require(script.Parent.Parent.Functions.Merge)
local Rays = require(script.Rays)
local Schedule = require(script.Schedule)
local Slice = require(script.Slice)
local Slots = require(script.Parent.Slots)
local State = require(script.Parent.Parent.Step.State)
local Store = require(script.Store)
local Types = require(script.Parent.Config.Types.AntiEsp)
local Verdicts = require(script.Verdicts)

local SLOTS: number = Constants.SLOTS
local PLAYER_RAYS: number = Constants.PLAYER_RAYS -- The rays a player pair's test has
local LYING_RAYS: number = Constants.LYING_RAYS -- A sleeper's or body's
local NONE: number = Store.NONE

-- A slot's kind as anti-ESP keeps it
local PLAYER: number = Store.PLAYER
local LYING: number = Store.LYING -- A sleeper or a body
local NPC: number = Store.NPC
local KIND_CODES: { [string]: number } = { Player = PLAYER, Sleeper = LYING, Body = LYING, Npc = NPC }

type Aim = Types.Aim
type AimPoint = Config.AimPoint
type AimPoints = Config.AimPoints
type Blocked = Types.Blocked
type Entry = Slots.Entry
type Heap = Types.Heap
type Posture = State.Posture
type Query = Types.Query
type ServerSettings = Config.ServerSettings
type Shared = Config.Shared
type State = State.State
type WholeState = Types.WholeState
type World = State.World

-- The types callers name through anti-ESP, which its types file holds
export type Answers = Types.Answers

local KindOf: { number } = Store.kindOf
local LifeOf: { number } = Store.lifeOf
local ChangesOf: { number } = Store.changesOf
local Ends: { vector } = Store.ends
local Held: { () -> () } = Store.held
local LyingDue: Heap = Store.lyingDue
local Whole: WholeState = Store.whole

local aimRays: (eye: vector, drift: vector, lookAhead: number, target: State) -> number = Rays.aimRays

local AntiEsp = {}

-- Keeps a slot's kind and generation as the slot table gives them, no kind for a free slot
local function note(slot: number, generation: number, entry: Entry?)
	local kind: number = NONE
	if entry ~= nil then
		kind = KIND_CODES[entry.kind]
	end

	if not entry or KindOf[slot + 1] == NONE then
		Store.serial += 1
		Store.lifetime[slot + 1] = Store.serial
	end

	-- A free slot cannot inherit a team when the wire generation eventually wraps.
	if not entry then
		buffer.writeu8(Store.teamLives, slot, 0)
	end

	KindOf[slot + 1] = kind
	LifeOf[slot + 1] = generation
	ChangesOf[slot + 1] += 1

	-- The next ask finds its viewer's own slot and team afresh, since two relay runs can come with no slice between
	Store.asker = nil
end

--[[
    The refusal of a posture's aim points past the rays a player pair's
    test has, built only then, or nil. AntiEsp.start raises it at level 2
--]]

local function aimRefusal(posture: Posture, points: AimPoints): string?
	local count: number = #points
	if count > PLAYER_RAYS then
		return `server.antiEsp.aim.{posture} is at most the {PLAYER_RAYS} rays a player pair's test has, not {count}`
	end

	return nil
end

-- A posture's aim points read into the arrays a test reads, their count already held to the rays
local function aimOf(points: AimPoints): Aim
	local count: number = #points
	local aim: Aim = { ups = {}, sides = {}, leads = {}, count = count }

	for index: number = 1, count do
		local point: AimPoint = points[index]
		aim.ups[index] = point.up
		aim.sides[index] = point.side
		aim.leads[index] = point.lead == true
	end

	return aim
end

--[[
    Starts anti-ESP with the game's checked tables, the server's world for
    each viewer's cleared eye, the states the server keeps by slot, blocked,
    true when a ray from origin along direction meets an occluder, and
    occluder, what such a ray meets, its instance or true, nil or false for
    none, which verdict memory alone asks, of a ray whose hit it may keep as
    a box; without it no box is kept. clock gives the seconds each slice's
    deadline is read on, os.clock when left out. It refuses more rays than
    a pair's test has, and runs once
--]]

function AntiEsp.start(
	settings: { shared: Shared, server: ServerSettings },
	world: World,
	states: { [number]: State },
	blocked: Blocked,
	occluder: Query?,
	clock: (() -> number)?
)
	if Store.started then
		error("AntiEsp.start runs once, and it has already run", 2)
	elseif type(settings) ~= "table" or type(world) ~= "table" or type(states) ~= "table" then
		error("AntiEsp.start takes the settings, the server's world and its states as tables", 2)
	elseif type(blocked) ~= "function" then
		error(`AntiEsp.start takes blocked as a function, not a {typeof(blocked)}`, 2)
	elseif occluder ~= nil and type(occluder) ~= "function" then
		error(`AntiEsp.start takes occluder as a function or nil, not a {typeof(occluder)}`, 2)
	elseif clock ~= nil and type(clock) ~= "function" then
		error(`AntiEsp.start takes clock as a function giving seconds or nil, not a {typeof(clock)}`, 2)
	end

	local server: ServerSettings = settings.server
	local refusal: string? = aimRefusal("Stand", server.antiEsp.aim.Stand)
		or aimRefusal("Crouch", server.antiEsp.aim.Crouch)
		or aimRefusal("Downed", server.antiEsp.aim.Downed)
	if refusal then
		error(refusal, 2)
	end

	local aims: { [Posture]: Aim } = {
		Stand = aimOf(server.antiEsp.aim.Stand),
		Crouch = aimOf(server.antiEsp.aim.Crouch),
		Downed = aimOf(server.antiEsp.aim.Downed),
	}

	local lyingRays: number = server.sleepers.rays
	if lyingRays > LYING_RAYS then
		error(`server.sleepers.rays is at most the {LYING_RAYS} rays a sleeper's test has, not {lyingRays}`, 2)
	end

	Store.started = true
	Store.space = world
	Store.bodies = states
	Casts.start(blocked, occluder, server.antiEsp.terrainBlocked)
	Store.clock = clock or os.clock
	Store.include = table.clone(server.antiEsp.include)

	Rays.start(server, aims, lyingRays)
	Schedule.start(server)
	Store.failOpen = server.antiEsp.failOpen
	Store.lyingShare = server.antiEsp.lyingShare

	for slot: number = 0, SLOTS - 1 do
		local generation: number, entry: Entry? = Slots.get(slot)
		note(slot, generation, entry)
	end

	-- Lives as long as the server, as anti-ESP does. The slot table never changes an entry it hands out, so a held
	-- change keeps its own
	Slots.onChange(function (slot: number, generation: number, _: Entry?, current: Entry?)
		Store.authorization += 1
		if Store.holding then
			table.insert(Held, function ()
				note(slot, generation, current)
			end)
		else
			note(slot, generation, current)
		end
	end)
end

--[[
    Sets whether each slice runs whole, from the next slice: its timers,
    walks and drains stop at its deadline as its tests do, and a slice
    after a cut begins at the step the deadline cut, past it when the cut
    came partway, and goes round all four, the timers oldest first, the
    walk from the viewer it stopped at and the drains from the queue after
    the one cut. Off, as it starts, they run to the end in their order
    whatever the time, reading no clock
--]]

function AntiEsp.useWhole(on: boolean)
	if type(on) ~= "boolean" then
		error(`AntiEsp.useWhole takes true or false, not {on}`, 2)
	end

	Whole.on = on
end

--[[
    Whether each slice runs whole, as AntiEsp.useWhole last set it
--]]

function AntiEsp.wholeOn(): boolean
	return Whole.on
end

--[[
    The near hidden rechecks since start, each a test that left a player
    pair hidden by its test before hidden on the near schedule, a pair's
    first test and one after a fail-open or a hold left out, and the
    seconds summed from each one's test before to it, on the clock each was
    settled on, changing nothing, so each dev bench reading them takes the
    difference between two of its own reads
--]]

function AntiEsp.near(): (number, number)
	return Store.nearChecks, Store.nearSeconds
end

--[[
    The pair tests run, the tests that left their pair hidden, and the
    player pairs that failed open, each since start, for the server's stats
--]]

function AntiEsp.counts(): (number, number, number)
	return Store.tests, Store.hiddenResults, Store.failOpens
end

--[[
    The slices the deadline cut short, since start, for the server's stats:
    every slice whose deadline had passed when its tests began or before
    their first test, which with the slice not running whole is one whose
    timers, walks and drains ran past its deadline, and, running whole,
    every slice whose timers, walks or drains its deadline stopped. A slice
    whose tests stop at its deadline after their first, as a busy one's
    do, isn't one
--]]

function AntiEsp.cuts(): number
	return Whole.cuts
end

--[[
    The sleepers' and bodies' pair tests run since the last call, and their
    pairs due and waiting untested in the slices' heap now, which a slice
    short of time leaves there and never fails open, for the server's stats
--]]

function AntiEsp.lying(): (number, number)
	local tests: number = Store.lyingTests
	Store.lyingTests = 0

	return tests, LyingDue.count - LyingDue.stale
end

-- The heightfield calls, blocking contacts and unresolved queries since the last read
function AntiEsp.terrain(): (number, number, number)
	local calls: number, hits: number, failures: number = Store.terrainCalls, Store.terrainHits, Store.terrainFailures
	Store.terrainCalls, Store.terrainHits, Store.terrainFailures = 0, 0, 0

	return calls, hits, failures
end

--[[
    The rays cast on the engine since the last call, for the server's stats
--]]

function AntiEsp.rays(): number
	local rays: number = Store.rays
	Store.rays = 0

	return rays
end

--[[
    Writes the points a player pair's rays from an eye aim at on a target,
    for its posture with no look-ahead, into into's first entries, and
    gives how many it wrote
--]]

function AntiEsp.aimPoints(eye: vector, target: State, into: { vector }): number
	if not Store.started then
		error("AntiEsp.aimPoints ran before AntiEsp.start", 2)
	end

	local count: number = aimRays(eye, vector.zero, 0, target)
	for index: number = 1, count do
		into[index] = Ends[index]
	end

	return count
end

-- Every function a part lists is defined with its signature, and every function a file defines is listed
local _: Types.Own, _: Types.Asks, _: Types.Verdicts, _: Types.Slice, _: Types.Memory, _: Types.Changes =
	AntiEsp, Asks, Verdicts, Slice, Memory, Changes
local _: typeof(AntiEsp), _: typeof(Asks), _: typeof(Verdicts), _: typeof(Slice), _: typeof(Memory), _: typeof(Changes) =
	AntiEsp :: Types.Own,
	Asks :: Types.Asks,
	Verdicts :: Types.Verdicts,
	Slice :: Types.Slice,
	Memory :: Types.Memory,
	Changes :: Types.Changes

-- Each sibling's functions join the module's table, and a name defined twice stops the load
Merge(AntiEsp, { Asks, Verdicts, Slice, Memory, Changes }, "AntiEsp")

return AntiEsp :: Types.AntiEsp
