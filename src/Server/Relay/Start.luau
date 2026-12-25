--[[
    The relay's start: the game's tables read once, the settings every turn
    reads and the ports handed to Turn, and the workers made while
    relay.workers is above 0
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Codec.Block)
local Budget = require(script.Parent.Budget)
local Clocks = require(script.Parent.Clocks)
local Config = require(script.Parent.Parent.Parent.Config)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Fields = require(script.Parent.Parent.Parent.Codec.Fields)
local Pool = require(script.Parent.Parent.RelayWorkers.Pool)
local Replay = require(script.Parent.Replay)
local Slots = require(script.Parent.Parent.Slots)
local Store = require(script.Parent.Store)
local Taps = require(script.Parent.Parent.Taps)
local Turn = require(script.Parent.Turn)
local Types = require(script.Parent.Parent.Config.Types.Relay)
local Wire = require(script.Parent.Wire)

local SLOTS: number = Constants.SLOTS
local RECORD_BYTES: number = Constants.RECORD_BYTES
local MAX_HELD: number = Constants.MAX_HELD
local BYTES_PER_KB: number = 1000 -- A budget's KB, as the design counts them
local TURN: number = 360 -- Degrees
local QUARTER_TURN: number = TURN / 4 -- The degrees a record's pitch steps reach either way
local WORKERS_FOLDER: string = "TreadRelayWorkers" -- The folder under ServerScriptService the workers are cloned into
local WINDOW_SECONDS: number = 10 -- How far back each clock's runs are kept, the span stats reads its p95 over

local SILENT: number = -1 -- A squared range no step falls inside, for a kind the game gives no range

-- A footstep's kinds by code from 1, each heard to the range keyed by its name in lower case
local STEPS: { Block.Step } = { "Walk", "Sprint", "Jump", "Land" }

local CLOCKS: { string } = Clocks.CLOCKS -- Every section the relay's clocks time, in their order

type Answers = Types.Answers
type Band = Config.Band
type Caps = Types.Caps
type Clock = Types.Clock
type Crowd = Config.Crowd
type Edge = Config.Edge
type Facts = Types.Facts
type Key = Types.Key
type Keyed = Types.Keyed
type OutOfView = Turn.OutOfView
type Passed = Types.Passed
type Ports = Types.Ports
type ServerSettings = Config.ServerSettings
type Settings = Types.Settings
type Shared = Config.Shared
type Viewer = Types.Viewer
type Worker = Types.Worker

local Records: buffer = Turn.world.records
local Keyed: Keyed = Store.keyed
local Earshot: { number } = Store.earshot
local Hosts: { Worker } = Store.hosts
local Frozen: Facts = Store.frozen
local Caps: Caps = Store.caps
local Ports: Ports = Store.ports
local Clock: Clock = Clocks.clock

local hear: (keys: { Key }, count: number, sequence: number) -> () = Replay.hear
local relayed: (keys: { Key }, count: number, block: Block.Block, data: buffer) -> () = Replay.relayed
local tapWithheld: (target: Key, block: Block.Block, data: buffer) -> () = Replay.tapWithheld
local tune: (bands: { Band }, edges: { Edge }) -> () = Budget.tune
local tuneCrowd: (crowd: Crowd?) -> () = Budget.tuneCrowd

local Start = {}

-- The squared range a footstep kind is heard to, or SILENT for a kind the game gives none
local function earshot(range: number?): number
	if range == nil then
		return SILENT
	end

	return range * range
end

-- The ports that reach the taps, each reading its member of Taps at the call and never at start, so nothing of Taps
-- past its flag is reached while no sink observes
local function observing(): boolean
	return Taps.observing
end

-- Whether a sink observes any of the first count keys
local function observes(keys: { Key }, count: number): boolean
	return Taps.observes(keys, count)
end

--[[
    Starts the relay with the game's tables and what it sends through: send
    fires one block to a viewer and the moderators watching it, and
    sendWithheld one withheld block to those moderators, each in one
    fireList over the relay's own list, valid during the call; traffic is
    Volt's count of the bytes sent to a viewer over the last second,
    isHidden is anti-ESP's answer for a pair, answers anti-ESP's export of
    them, and asked takes a viewer's asks whose quiet bit was set in their
    place, both of which relay.workers above 0 needs. passed, when given,
    takes each viewer relay.budget leaves, with the slots its view tracks,
    so anti-ESP keeps its pairs as an ask would. It runs once
--]]

function Start.start(
	settings: Settings,
	send: (keys: { Key }, data: buffer) -> (),
	sendWithheld: (keys: { Key }, data: buffer) -> (),
	traffic: (key: Key) -> number,
	isHidden: (viewer: Viewer, slot: number) -> boolean,
	answers: ((viewers: { Viewer }) -> Answers)?,
	asked: ((viewer: Viewer, slots: { number }, count: number) -> ())?,
	passed: Passed?
)
	if Store.started then
		error("Relay.start runs once, and it has already run", 2)
	elseif
		type(send) ~= "function"
		or type(sendWithheld) ~= "function"
		or type(traffic) ~= "function"
		or type(isHidden) ~= "function"
	then
		error("Relay.start takes send, sendWithheld, traffic and isHidden as functions", 2)
	elseif passed ~= nil and type(passed) ~= "function" then
		error(`Relay.start takes anti-ESP's passed as a function or nil, not a {typeof(passed)}`, 2)
	elseif settings.clock ~= nil and type(settings.clock) ~= "function" then
		error(`Relay.start takes its clock as a function or nil, not a {typeof(settings.clock)}`, 2)
	end

	local shared: Shared = settings.shared
	local server: ServerSettings = settings.server
	local relay: { read changes: boolean?, read workers: number?, read clocks: boolean?, read past: boolean? }? =
		server.relay

	local workers: number = 0
	if relay and relay.workers then
		workers = relay.workers
	end

	if workers > 0 and type(answers) ~= "function" then
		error("Relay.start takes anti-ESP's answers as a function while relay.workers is above 0", 2)
	elseif workers > 0 and type(asked) ~= "function" then
		error("Relay.start takes anti-ESP's asked as a function while relay.workers is above 0", 2)
	end

	Store.started = true
	Store.layout = settings.layout
	Keyed.hash = Fields.hash(settings.layout)
	Keyed.gravity = shared.step.gravity
	Store.limits = { lean = shared.step.lean, headCone = shared.step.headCone }

	local relayRate: number = shared.rates.relay
	Store.shotTicks = math.ceil(server.shotNear.seconds * relayRate)
	Store.strideWalk = server.footsteps.stride.walk
	Store.strideSprint = server.footsteps.stride.sprint

	for code: number, step: Block.Step in STEPS do
		Earshot[code] = earshot(server.footsteps.range[string.lower(step)])
	end

	-- The cone's half-angle as its cosine squared, so a turn measures it with no square root
	local outOfView: OutOfView? = nil
	local cone: { rate: number, cone: number, radius: number }? = server.tiers.outOfView
	if cone then
		local cosine: number = math.cos(math.rad(cone.cone))
		outOfView = {
			rate = cone.rate,
			radiusSquared = cone.radius ^ 2,
			cosineSquared = cosine * cosine,
			wide = cone.cone > QUARTER_TURN,
		}
	end

	if relay and relay.changes then
		Store.changes = true
	end

	tune(server.tiers.bands, server.tiers.edges)
	tuneCrowd(server.tiers.crowd)

	-- Each section's ring holds WINDOW_SECONDS of runs
	if relay and relay.clocks then
		Clock.on = true
		Clock.capacity = math.ceil(WINDOW_SECONDS * relayRate)

		for _, name: string in CLOCKS do
			Clock.rings[name] = { times = table.create(Clock.capacity, 0), held = 0, head = 0, last = 0 }
		end
	end

	-- Plain values only, since a worker's setup takes the same table across its Actor's boundary
	local turnSettings: Turn.Settings = {
		relayRate = relayRate,
		enter = server.relevancy.enter,
		leave = server.relevancy.leave,
		sleepers = server.sleepers.radius,
		npcs = server.npcs.range,
		weightNear = server.weights.near,
		weightFar = server.weights.far,
		weightShooter = server.weights.shooter,
		weightCone = server.weights.cone,
		shotRate = server.shotNear.rate,
		soft = server.budget.soft * BYTES_PER_KB,
		hard = server.budget.hard * BYTES_PER_KB,
		npcNearSquared = server.npcs.near ^ 2,
		npcFarRate = server.npcs.farRate,
		earshot = Earshot,
		outOfView = outOfView,
		changes = Store.changes,
		clocks = Clock.on,
		past = relay ~= nil and relay.past == true,
		delayMin = server.rewind.delayMin,
		delayMax = server.rewind.delayMax,
	}

	Ports.send = send
	Ports.sendWithheld = sendWithheld
	Ports.traffic = traffic
	Ports.isHidden = isHidden
	Caps.passed = passed
	Caps.clock = settings.clock or os.clock

	Turn.start(turnSettings, {
		send = send,
		sendWithheld = sendWithheld,
		heard = hear,
		traffic = traffic,
		isHidden = isHidden,
		valid = Slots.valid,
		observing = observing,
		observes = observes,
		relayed = relayed,
		withheld = tapWithheld,
	})

	if workers > 0 and answers and asked then
		Ports.answersOf = answers
		Ports.asked = asked
		Store.useWorkers = true
		Frozen.records = buffer.create(SLOTS * RECORD_BYTES)
		Frozen.helds = buffer.create(SLOTS * MAX_HELD)
		Frozen.heldLengths = buffer.create(SLOTS)
		Frozen.generations = buffer.create(SLOTS)

		for index: number = 1, workers do
			Hosts[index] = {
				views = 0,
				list = {},
				places = {},
				count = 0,
				watchers = 0,
				hands = {},
				own = buffer.create(0),
				calls = Wire.calls(),
				reader = Wire.reader(Records),
				round = 0,
				failure = nil,
				resend = false,
				sent = 0,
			}
		end

		Store.workers = Pool.new(workers, WORKERS_FOLDER, script.Parent.Remote, turnSettings)
	end
end

return Start
