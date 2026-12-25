--[[
    The checks across keys that a spec can't give: pairs in order, the
    collision functions, the mantle and slide in ticks, the aim points, the
    relay's needs, the bands and their edges, and the crowd cap
--]]

--!strict
local Constants = require(script.Parent.Parent.Constants)
local Math = require(script.Parent.Parent.Step.Math)
local Specs = require(script.Parent.Specs)
local Timing = require(script.Parent.Parent.Step.Config.Timing)
local Walk = require(script.Parent.Walk)

local VELOCITY_LIMIT: number = Constants.VELOCITY_LIMIT
local TIMER_LIMIT: number = Constants.TIMER_LIMIT -- The most ticks a mantle or a stride takes, each a u8
local PLAYER_RAYS: number = Constants.PLAYER_RAYS -- The rays anti-ESP's player pair test has
local MAX_BANDS: number = Constants.MAX_BANDS -- The distance bands the relay takes

local SHARED_PATH: string = Specs.SHARED_PATH
local SERVER_PATH: string = Specs.SERVER_PATH
local CLIENT_PATH: string = Specs.CLIENT_PATH

local COLLISION_FUNCTIONS: { string } = { "ray", "sweep", "rest", "sphere" }

type Pair = Specs.Pair

local Checks = {}

-- The value at a dotted path of string keys inside a table
local function lookup(root: any, path: string): any
	local value: any = root

	for _, key: string in string.split(path, ".") do
		value = value[key]
	end

	return value
end

--[[
    Refuses the second key of each pair that isn't above the first, or at
    least it where the pair lets the two be equal
--]]

function Checks.ordered(list: { Pair }, root: any, path: string)
	for _, pair: Pair in list do
		local low: number = lookup(root, pair.low)
		local high: number = lookup(root, pair.high)

		if high < low or (high == low and not pair.equal) then
			local relation: string = pair.equal and "at least" or "above"
			Walk.refuse(`{path}.{pair.high}`, `a number {relation} {path}.{pair.low}'s {low}`, high)
		end
	end
end

--[[
    Refuses a ragdoll joint whose twist runs backward, its upper limit
    below its lower, naming the upper limit as a pair's refusal does
--]]

function Checks.joints(client: any)
	local limits: any = client.bodies.jointLimits

	for _, joint: any in Walk.sortedKeys(limits) do
		local limit: any = limits[joint]
		local path: string = Walk.join(`{CLIENT_PATH}.bodies.jointLimits`, joint)

		if limit.twistUpper < limit.twistLower then
			Walk.refuse(
				`{path}.twistUpper`,
				`a number at least {path}.twistLower's {limit.twistLower}`,
				limit.twistUpper
			)
		end
	end
end

--[[
    Refuses a collision table that gives some of the four functions but not
    all, or none of them and no include list for engine casts
--]]

local function checkCollision(collision: any)
	local given: boolean = false

	for _, name: string in COLLISION_FUNCTIONS do
		if collision[name] ~= nil then
			given = true
		end
	end

	for _, name: string in COLLISION_FUNCTIONS do
		if given and collision[name] == nil then
			Walk.refuse(`{SHARED_PATH}.collision.{name}`, "a function, since another collision function is given", nil)
		end
	end

	if not given and collision.include == nil then
		Walk.refuse(`{SHARED_PATH}.collision.include`, "a list of Instances, since no collision function is given", nil)
	end
end

--[[
    Refuses a mantle time that rounds to no tick at the simulation rate, or
    to more than the mantle's u8 progress counts, rounded as the mantle
    rounds it from the time a tick covers, and a mantle reach whose move to
    the face in one tick would be a speed OwnerState can't hold. The game's
    optional mantle exclusions must be a list, possibly empty
--]]

local function checkMantle(shared: any)
	local rate: number = shared.rates.simulation
	local mantleTime: number = shared.step.mantleTime
	local ticks: number = math.round(mantleTime / (1 / rate))

	if ticks < 1 or ticks > TIMER_LIMIT then
		local expected: string =
			`a time that rounds to 1 to {TIMER_LIMIT} ticks at {SHARED_PATH}.rates.simulation's {rate}`
		Walk.refuse(`{SHARED_PATH}.step.mantleTime`, expected, mantleTime)
	end

	local reach: number = shared.step.mantleReach
	if Math.quantizeVelocity(reach * rate) >= VELOCITY_LIMIT then
		local expected: string =
			`a reach a tick covers below {VELOCITY_LIMIT} studs/s at {SHARED_PATH}.rates.simulation's {rate}`
		Walk.refuse(`{SHARED_PATH}.step.mantleReach`, expected, reach)
	end

	local exclude: any = shared.step.mantleExclude
	if exclude then
		for place: number, key: any in Walk.sortedKeys(exclude) do
			if key ~= place then
				local path: string = Walk.join(`{SHARED_PATH}.step.mantleExclude`, key)
				Walk.refuse(path, "no value, since mantle exclusions are a list from 1 with no gap", exclude[key])
			end
		end
	end
end

-- A partial tick counts as a full one, so the step never shortens a required hold
local function checkTime(path: string, seconds: number, rate: number)
	if math.ceil(seconds * rate) > TIMER_LIMIT then
		local expected: string = `a time of at most {TIMER_LIMIT} ticks at {SHARED_PATH}.rates.simulation's {rate}`
		Walk.refuse(path, expected, seconds)
	end
end

--[[
    The sprint and crouch timers must fit their shared byte, and a slide's
    stop must be below its start and its top speed at least its start
--]]

local function checkStride(shared: any)
	local rate: number = shared.rates.simulation
	checkTime(`{SHARED_PATH}.step.sprintRamp`, shared.step.sprintRamp or Timing.sprintRamp, rate)

	local slide: any = shared.step.slide
	if slide == nil then
		return
	end

	local path: string = `{SHARED_PATH}.step.slide`
	if slide.stop >= slide.start then
		Walk.refuse(`{path}.stop`, `a number below {path}.start's {slide.start}`, slide.stop)
	elseif slide.max < slide.start then
		Walk.refuse(`{path}.max`, `a number at least {path}.start's {slide.start}`, slide.max)
	end

	checkTime(`{path}.hold`, slide.hold or Timing.hold, rate)
	checkTime(`{path}.momentum`, slide.momentum or Timing.momentum, rate)
	-- Old tables keep their original rounded bound. The step never reads the deprecated value
	if slide.cooldown ~= nil and math.round(slide.cooldown / (1 / rate)) > TIMER_LIMIT then
		local expected: string =
			`a time that rounds to at most {TIMER_LIMIT} ticks at {SHARED_PATH}.rates.simulation's {rate}`
		Walk.refuse(`{path}.cooldown`, expected, slide.cooldown)
	end
end

--[[
    Checks the shared table against its spec, then each check across its
    keys, erroring on the first key missing or wrong
--]]

function Checks.shared(shared: any)
	Walk.check(Specs.SHARED, shared, SHARED_PATH)
	checkCollision(shared.collision)
	Checks.ordered(Specs.SHARED_PAIRS, shared, SHARED_PATH)
	checkMantle(shared)
	checkStride(shared)
end

--[[
    Refuses a posture's aim points that are no list numbered from 1 with no
    gap, or that hold none or more than the rays a player pair's test has,
    naming the first place that breaks it
--]]

function Checks.aim(server: any)
	local aim: any = server.antiEsp.aim

	for _, posture: string in Walk.sortedKeys(aim) do
		local points: any = aim[posture]
		local path: string = `{SERVER_PATH}.antiEsp.aim.{posture}`

		for place: number, key: any in Walk.sortedKeys(points) do
			if key ~= place then
				Walk.refuse(
					Walk.join(path, key),
					"no value, since a posture's points are a list from 1 with no gap",
					points[key]
				)
			elseif place > PLAYER_RAYS then
				Walk.refuse(
					Walk.join(path, key),
					`no value, since a player pair's test has {PLAYER_RAYS} rays`,
					points[key]
				)
			end
		end

		if points[1] == nil then
			Walk.refuse(Walk.join(path, 1), "a point, since each posture aims at least one ray", nil)
		end
	end
end

--[[
    Refuses relay workers with no timeout for the rounds they take, since
    every round out waits on it, and a reveal's past without records as
    changes, since only they keep the history it comes from
--]]

function Checks.relay(server: any)
	local relay: any = server.relay
	if relay == nil then
		return
	end

	local path: string = `{SERVER_PATH}.relay`
	if relay.workers ~= nil and relay.workers ~= 0 and relay.timeout == nil then
		Walk.refuse(`{path}.timeout`, `{Walk.EXPECTED.positive}, since {path}.workers is {relay.workers}`, nil)
	elseif relay.past == true and relay.changes ~= true then
		Walk.refuse(`{path}.changes`, `true, since {path}.past is true`, relay.changes)
	end
end

--[[
    Refuses the far rate under load with no relay budget, since its runs
    are counted over and under that budget
--]]

function Checks.underLoad(server: any)
	local relay: any = server.relay
	if server.tiers.underLoad == nil or (relay ~= nil and relay.budget ~= nil) then
		return
	end

	Walk.refuse(
		`{SERVER_PATH}.relay.budget`,
		`{Walk.EXPECTED.nonNegative}, since {SERVER_PATH}.tiers.underLoad is given`,
		nil
	)
end

--[[
    Refuses a share of anti-ESP's slice kept for sleepers and bodies that is
    more than the slice
--]]

function Checks.lyingShare(server: any)
	local path: string = `{SERVER_PATH}.antiEsp`
	local slice: number = server.antiEsp.slice
	local share: number = server.antiEsp.lyingShare

	if share > slice then
		Walk.refuse(`{path}.lyingShare`, `a number at most {path}.slice's {slice}`, share)
	end
end

-- Refuses a list that isn't numbered from 1 with no gap, naming the first key that breaks it, and gives its length
local function lengthOf(list: any, path: string): number
	local keys: { any } = Walk.sortedKeys(list)
	for place: number, key: any in keys do
		if key ~= place then
			Walk.refuse(Walk.join(path, key), "no value, since it is a list from 1 with no gap", list[key])
		end
	end

	return #keys
end

--[[
    Refuses distance bands that are no list, none or more than MAX_BANDS,
    or with a floor above its aim, and edges that are no list of one fewer,
    or with an enter not below its leave or not above the leave of the edge
    before it, each named by its path under the one given
--]]

function Checks.bands(bands: any, edges: any, path: string)
	local bandsPath: string = `{path}.bands`
	local edgesPath: string = `{path}.edges`
	local count: number = lengthOf(bands, bandsPath)
	local edgeCount: number = lengthOf(edges, edgesPath)

	if count == 0 then
		Walk.refuse(Walk.join(bandsPath, 1), "a band, since the relay sends in at least one", nil)
	elseif count > MAX_BANDS then
		local most: string = `no value, since the relay takes at most {MAX_BANDS} bands`
		Walk.refuse(Walk.join(bandsPath, MAX_BANDS + 1), most, bands[MAX_BANDS + 1])
	elseif edgeCount < count - 1 then
		Walk.refuse(Walk.join(edgesPath, edgeCount + 1), `an edge, since {count} bands have {count - 1}`, nil)
	elseif edgeCount > count - 1 then
		Walk.refuse(Walk.join(edgesPath, count), `no value, since {count} bands have {count - 1} edges`, edges[count])
	end

	for place: number = 1, count do
		local band: any = bands[place]
		local at: string = Walk.join(bandsPath, place)

		if band.floor > band.aim then
			Walk.refuse(`{at}.floor`, `a number at most {at}.aim's {band.aim}`, band.floor)
		end
	end

	for place: number = 1, edgeCount do
		local edge: any = edges[place]
		local at: string = Walk.join(edgesPath, place)

		if edge.leave <= edge.enter then
			Walk.refuse(`{at}.leave`, `a number above {at}.enter's {edge.enter}`, edge.leave)
		elseif place > 1 and edge.enter <= edges[place - 1].leave then
			local inner: string = Walk.join(edgesPath, place - 1)
			Walk.refuse(`{at}.enter`, `a number above {inner}.leave's {edges[place - 1].leave}`, edge.enter)
		end
	end
end

--[[
    Refuses a crowd cap whose floor is above the rate the rest aim for,
    named by its path under the one given
--]]

function Checks.crowd(crowd: any, path: string)
	if crowd ~= nil and crowd.floor > crowd.rate then
		Walk.refuse(`{path}.floor`, `a number at most {path}.rate's {crowd.rate}`, crowd.floor)
	end
end

-- The server spec checks the optional terrain function without calling it, before the checks across keys
function Checks.server(server: any)
	Walk.check(Specs.SERVER, server, SERVER_PATH)
	Checks.ordered(Specs.SERVER_PAIRS, server, SERVER_PATH)
	Checks.bands(server.tiers.bands, server.tiers.edges, `{SERVER_PATH}.tiers`)
	Checks.crowd(server.tiers.crowd, `{SERVER_PATH}.tiers.crowd`)
	Checks.aim(server)
	Checks.lyingShare(server)
	Checks.relay(server)
	Checks.underLoad(server)
end

return Checks
