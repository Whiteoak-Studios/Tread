--[[
    The dev server's frame hold: holds each frame to its set length at
    PreAnimation, keeps the readings in windows of fixed histograms, and
    gives each run of the live panel's queue a window, published as it closes
--]]

--!strict
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local Stats = game:GetService("Stats")

local Histogram = require(script.Histogram)

local FRAME_SECONDS: number = require(ServerScriptService.Server.Config.Limiter).frameSeconds
local FOLDER: string = require(ServerScriptService.Server.Config.Limiter).folder
local BUSY: Bins = require(ServerScriptService.Server.Config.Limiter).busy
local HEARTBEAT_TIME: Bins = require(ServerScriptService.Server.Config.Limiter).heartbeatTime
local DELTA: Bins = require(ServerScriptService.Server.Config.Limiter).delta
local LIMITER: Bins = require(ServerScriptService.Server.Config.Limiter).limiter
local MILLISECONDS_PER_SECOND: number = 1000
local MICROSECONDS_PER_SECOND: number = 1e6
local FIGURE: string = "%.3f" -- Each figure a line prints, to the thousandth

type Bins = { width: number, bins: number }

-- One window's counts and histograms, each histogram made at its full size as the window opens
export type Window = {
	name: string,
	index: number?, -- Its place among the run windows, from 1, nil for a window opened by hand
	startClock: number, -- os.clock() as it opened
	startTime: number, -- time() as it opened
	startHeapKb: number, -- The Luau heap as it opened, read after its histograms were made
	heartbeats: number,
	unheld: number, -- Heartbeats with no hold since the one before
	refused: number, -- Holds refused, each a second PreAnimation before a Heartbeat
	over: number, -- Frames busy past FRAME_SECONDS
	busy: Histogram.Histogram, -- Each frame's busy time, in ms
	spun: Histogram.Histogram, -- Stats.HeartbeatTime on the frames marked spun, in ms
	unspun: Histogram.Histogram, -- And on the rest
	delta: Histogram.Histogram, -- Heartbeat's deltaTime, in ms
	limiter: Histogram.Histogram, -- The limiter's own time each hold, in µs
}

type Busy = { p50: number, p90: number, p95: number, p99: number, max: number, over: number }
type Spread = { p50: number, p95: number, max: number, count: number }
type Delta = { p50: number, p99: number, max: number }
type Own = { p50: number, p95: number, p99: number, max: number }
type Overflow = { busy: number, spun: number, unspun: number, delta: number, limiter: number }

-- A closed window's figures, as its JSON holds them; a histogram with no reading gives 0 for each figure
export type Summary = {
	name: string,
	index: number?,
	heartbeats: number,
	seconds: number, -- By os.clock()
	rate: number, -- Heartbeats a second
	unheld: number,
	refused: number,
	timeDriftMs: number, -- time()'s span less os.clock()'s
	busyMs: Busy, -- over counts the frames busy past FRAME_SECONDS
	fpsP10: number, -- 1,000 over the larger of the busy p90 and the frame, in ms, or 0 with no frame held
	heartbeatTimeMs: { spun: Spread, unspun: Spread },
	deltaMs: Delta,
	limiterUs: Own,
	heapKb: { start: number, finish: number },
	overflow: Overflow, -- Readings past each histogram's top bin
}

local Open: { Window } = {} -- Every window open, in the order they opened
local Windows: Folder? = nil -- Where run windows are published, made as the hold starts
local Following: string? = nil -- The run the run window open follows
local RunWindow: Window? = nil
local Runs: number = 0 -- Run windows opened since the hold started
local LastRelease: number = 0 -- When the last hold let its frame go
local Held: boolean = false -- Whether the frame since the last Heartbeat has been held
local Spun: boolean = false -- Whether the frame running was marked spun
local HeartbeatSeconds: number = 0 -- The Heartbeat handler's own time on the frame before

local Limiter = {}

--[[
    A window with each histogram made, its clock, time and heap read last
    so its own tables never read as growth
--]]

local function begin(name: string, index: number?): Window
	local window: Window = {
		name = name,
		index = index,
		startClock = 0,
		startTime = 0,
		startHeapKb = 0,
		heartbeats = 0,
		unheld = 0,
		refused = 0,
		over = 0,
		busy = Histogram.new(BUSY.width, BUSY.bins),
		spun = Histogram.new(HEARTBEAT_TIME.width, HEARTBEAT_TIME.bins),
		unspun = Histogram.new(HEARTBEAT_TIME.width, HEARTBEAT_TIME.bins),
		delta = Histogram.new(DELTA.width, DELTA.bins),
		limiter = Histogram.new(LIMITER.width, LIMITER.bins),
	}

	table.insert(Open, window)

	window.startClock = os.clock()
	window.startTime = time()
	window.startHeapKb = gcinfo()

	return window
end

-- Opens a window by hand, beside any others open, which counts every frame until it is closed
function Limiter.open(name: string): Window
	return begin(name, nil)
end

-- A histogram's figures as a summary gives Stats.HeartbeatTime
local function spread(histogram: Histogram.Histogram): Spread
	return {
		p50 = histogram:percentile(50),
		p95 = histogram:percentile(95),
		max = histogram:max(),
		count = histogram:count(),
	}
end

--[[
    Closes an open window and gives its figures, its clock, time and heap
    read before anything allocates. A window closes once
--]]

function Limiter.close(window: Window): Summary
	local finishClock: number = os.clock()
	local finishTime: number = time()
	local finishHeapKb: number = gcinfo()

	local at: number? = table.find(Open, window)
	if not at then
		error(`The limiter's window {window.name} is not open`, 2)
	end

	table.remove(Open, at)

	local seconds: number = finishClock - window.startClock
	local busy: Histogram.Histogram = window.busy
	local busyP90: number = busy:percentile(90)
	local frameMs: number = FRAME_SECONDS * MILLISECONDS_PER_SECOND

	return {
		name = window.name,
		index = window.index,
		heartbeats = window.heartbeats,
		seconds = seconds,
		rate = seconds > 0 and window.heartbeats / seconds or 0,
		unheld = window.unheld,
		refused = window.refused,
		timeDriftMs = (finishTime - window.startTime - seconds) * MILLISECONDS_PER_SECOND,
		busyMs = {
			p50 = busy:percentile(50),
			p90 = busyP90,
			p95 = busy:percentile(95),
			p99 = busy:percentile(99),
			max = busy:max(),
			over = window.over,
		},
		fpsP10 = busy:count() > 0 and MILLISECONDS_PER_SECOND / math.max(busyP90, frameMs) or 0,
		heartbeatTimeMs = { spun = spread(window.spun), unspun = spread(window.unspun) },
		deltaMs = {
			p50 = window.delta:percentile(50),
			p99 = window.delta:percentile(99),
			max = window.delta:max(),
		},
		limiterUs = {
			p50 = window.limiter:percentile(50),
			p95 = window.limiter:percentile(95),
			p99 = window.limiter:percentile(99),
			max = window.limiter:max(),
		},
		heapKb = { start = window.startHeapKb, finish = finishHeapKb },
		overflow = {
			busy = busy:overflow(),
			spun = window.spun:overflow(),
			unspun = window.unspun:overflow(),
			delta = window.delta:overflow(),
			limiter = window.limiter:overflow(),
		},
	}
end

-- A figure to the thousandth
local function figure(value: number): string
	return string.format(FIGURE, value)
end

--[[
    One line of a window's figures for the Output, from its summary or its
    JSON decoded. A window that held no frame says so, every figure 0
--]]

function Limiter.line(summary: Summary): string
	local label: string = summary.index and `Limiter run {summary.index} {summary.name}` or `Limiter {summary.name}`
	local spun: Spread = summary.heartbeatTimeMs.spun
	local unspun: Spread = summary.heartbeatTimeMs.unspun
	local pace: string = `{summary.heartbeats} Heartbeats in {figure(summary.seconds)} s`
	local rate: string = `{figure(summary.rate)} a second, {summary.unheld} unheld, {summary.refused} refused`

	if spun.count + unspun.count == 0 then
		return `{label}: no frame held, so each figure reads 0; {pace}, {rate}`
	end

	local busy: Busy = summary.busyMs
	local delta: Delta = summary.deltaMs
	local own: Own = summary.limiterUs
	local overflow: Overflow = summary.overflow

	local drift: string = `time() drifts {figure(summary.timeDriftMs)} ms`
	local busyLow: string = `busy ms p50 {figure(busy.p50)}, p90 {figure(busy.p90)}, p95 {figure(busy.p95)}`
	local busyHigh: string = `p99 {figure(busy.p99)}, max {figure(busy.max)}, {busy.over} past the frame`
	local fps: string = `server FPS p10 {figure(summary.fpsP10)}`
	local spunMs: string = `spun p50 {figure(spun.p50)}, p95 {figure(spun.p95)}, max {figure(spun.max)}`
	local unspunMs: string = `unspun p50 {figure(unspun.p50)}, p95 {figure(unspun.p95)}, max {figure(unspun.max)}`
	local deltaMs: string = `deltaTime ms p50 {figure(delta.p50)}, p99 {figure(delta.p99)}, max {figure(delta.max)}`
	local ownLow: string = `limiter µs p50 {figure(own.p50)}, p95 {figure(own.p95)}`
	local ownHigh: string = `p99 {figure(own.p99)}, max {figure(own.max)}`
	local heap: string = `heap {summary.heapKb.start} KB to {summary.heapKb.finish} KB`
	local pastBusy: string = `busy {overflow.busy}, spun {overflow.spun}, unspun {overflow.unspun}`
	local pastRest: string = `deltaTime {overflow.delta}, limiter {overflow.limiter}`

	return `{label}: {pace}, {rate}, {drift}; {busyLow}, {busyHigh}; {fps}; HeartbeatTime ms {spunMs} of {spun.count}, {unspunMs} of {unspun.count}; {deltaMs}; {ownLow}, {ownHigh}; {heap}; past the top bin: {pastBusy}, {pastRest}`
end

-- Marks the frame running as spun, which its hold files Stats.HeartbeatTime under
function Limiter.mark()
	Spun = true
end

--[[
    PreAnimation's hold, at most once a Heartbeat: records the frame's busy
    time since the last release, spins until a frame after that release,
    then releases. A frame already past it goes at once
--]]

local function hold()
	local now: number = os.clock()

	if Held then
		for _, window: Window in Open do
			window.refused += 1
		end

		return
	end

	Held = true

	-- The mark covers the frame this hold closes, its Heartbeat included
	local spun: boolean = Spun
	Spun = false

	local busySeconds: number = now - LastRelease
	local busyMs: number = busySeconds * MILLISECONDS_PER_SECOND
	local heartbeatMs: number = Stats.HeartbeatTime * MILLISECONDS_PER_SECOND

	for _, window: Window in Open do
		window.busy:add(busyMs)

		if busySeconds > FRAME_SECONDS then
			window.over += 1
		end

		local heartbeatTime: Histogram.Histogram = spun and window.spun or window.unspun
		heartbeatTime:add(heartbeatMs)
	end

	-- The limiter's own time is this hold's up to here and the Heartbeat handler's on the frame before
	local limiterUs: number = (os.clock() - now + HeartbeatSeconds) * MICROSECONDS_PER_SECOND
	for _, window: Window in Open do
		window.limiter:add(limiterUs)
	end

	local releaseAt: number = LastRelease + FRAME_SECONDS
	repeat
		local spinning: number = os.clock()
	until spinning >= releaseAt

	LastRelease = os.clock()
end

-- Heartbeat's count: each window's Heartbeat and deltaTime, and whether a hold came since the one before
local function count(deltaTime: number)
	local deltaMs: number = deltaTime * MILLISECONDS_PER_SECOND

	for _, window: Window in Open do
		window.heartbeats += 1
		window.delta:add(deltaMs)

		if not Held then
			window.unheld += 1
		end
	end

	Held = false
end

-- Publishes a closed run window under the folder, named by its index, and prints its line
local function publish(summary: Summary)
	local value: StringValue = Instance.new("StringValue")
	value.Name = `{summary.index}`
	value.Value = HttpService:JSONEncode(summary)
	value.Parent = Windows

	print(Limiter.line(summary))
end

--[[
    Follows the live panel's run going: a change closes the run window open
    and publishes it, and a run opens the next. The queue never lists one
    run twice in a row, which would read as one run
--]]

local function follow(name: string?)
	if name == Following then
		return
	end

	Following = name

	local open: Window? = RunWindow
	RunWindow = nil

	if open then
		publish(Limiter.close(open))
	end

	if name then
		Runs += 1
		RunWindow = begin(name, Runs)
	end
end

--[[
    Starts the hold for the life of the server: makes the folder run windows
    are published in, then holds at PreAnimation and counts at Heartbeat,
    where running, the live panel's run going, is followed. It runs once a
    server
--]]

function Limiter.start(running: () -> string?)
	if Windows then
		error("Limiter.start runs once a server, and it has already run", 2)
	end

	local windows: Folder = Instance.new("Folder")
	windows.Name = FOLDER
	windows.Parent = ServerStorage
	Windows = windows

	LastRelease = os.clock()

	-- Both live as long as the server, and nothing disconnects them
	RunService.PreAnimation:Connect(hold)
	RunService.Heartbeat:Connect(function (deltaTime: number)
		local entered: number = os.clock()
		count(deltaTime)
		local name: string? = running()
		HeartbeatSeconds = os.clock() - entered

		-- A switch of run window stays out of the limiter's own time, so no run's first hold carries the last one's close
		follow(name)
	end)
end

-- Whether the hold has started
function Limiter.on(): boolean
	return Windows ~= nil
end

return Limiter
