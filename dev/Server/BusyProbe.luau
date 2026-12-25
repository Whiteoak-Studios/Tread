--[[
    The busy probe as plain functions: each frame's stamps closed into its
    five gaps, a window's histograms of them, its summary and its line, with
    the limiter's Histogram class handed in by the caller
--]]

--!strict
local MILLISECONDS_PER_SECOND: number = 1000
local PAIR_RUNS: number = 2 -- The Heartbeat pair's handlers run in a frame, each once
local FIGURE: string = "%.3f" -- Each figure a line prints, to the thousandth

-- What the probe uses of the limiter's Histogram class, each self any since the class types it as its own
type Histogram = {
	add: (self: any, reading: number) -> (),
	percentile: (self: any, percent: number) -> number,
	max: (self: any) -> number,
}

export type Class = { new: (width: number, bins: number) -> Histogram }
export type Bins = { width: number, bins: number }

-- One frame's stamps by os.clock(), one record reused frame to frame, with a stamp not taken reading 0
export type Frame = {
	start: number, -- The limiter's start, or with the limiter off the probe's PreAnimation entry
	entered: number, -- The probe's PreAnimation entry
	preSimulation: number,
	postSimulation: number,
	heartbeat: number, -- The Heartbeat pair's later member's exit
	finish: number, -- The limiter's deferred end stamp, or with the limiter off the pair's own
	stamped: number, -- The pair's own deferred stamp
	deltaTime: number, -- Heartbeat's, in seconds
	aFirst: boolean, -- Whether the pair's A ran ahead of its B
	preAnimations: number, -- How many times the probe's PreAnimation handler ran in the frame
	postSimulations: number, -- And its PostSimulation handler
	heartbeats: number, -- And the pair's two handlers together
}

-- One window's histograms, in ms, and its counts, each made at its full size as the window opens
export type Probe = {
	afterStart: Histogram, -- Start to PreSimulation
	simulation: Histogram, -- PreSimulation to PostSimulation
	afterSimulation: Histogram, -- PostSimulation to the Heartbeat exit
	afterHeartbeat: Histogram, -- The Heartbeat exit to the finish
	idle: Histogram, -- The finish to the next start
	sum: Histogram, -- The first four together, start to finish, the limiter's busy time
	frame: Histogram, -- All five, start to the next start
	delta: Histogram, -- Heartbeat's deltaTime
	sums: { number }, -- Busy summed each second of the window, by the second its frame closed in
	counts: { number }, -- And the frames summed
	startClock: number, -- os.clock() as the window opened
	lastStart: number, -- The start of the last frame closed, 0 before the first
	frames: number, -- Frames in the histograms
	odd: number, -- Frames left out for a handler's runs, their order or a start that never moved on
	late: number, -- Frames left out with the finish before the Heartbeat exit
	spilled: number, -- With the finish after the next start
	uncovered: number, -- With the pair's own stamp before the Heartbeat exit
	aFirst: number, -- Frames counted whose pair ran A first
	before: number, -- Frames counted whose PreAnimation entry came before the start
}

type Gap = { p50: number, p90: number, p95: number, p99: number, max: number }
type Pair = { p50: number, p99: number }
type Gaps = { afterStart: Gap, simulation: Gap, afterSimulation: Gap, afterHeartbeat: Gap, idle: Gap }

-- A window's figures, as its JSON holds them; a histogram with no reading gives 0 for each figure
export type Summary = {
	heartbeats: number,
	seconds: number, -- By os.clock()
	rate: number, -- Heartbeats a second
	frames: number,
	odd: number,
	late: number,
	spilled: number,
	uncovered: number,
	aFirst: number,
	before: number,
	gapsMs: Gaps,
	sumMs: Pair, -- Busy, start to finish
	frameMs: Pair,
	deltaMs: Pair,
	perSecondMs: { number }, -- Busy's mean each second, 0 for a second with no frame
}

local BusyProbe = {}

-- A window's probe, its histograms of bins and its per-second series of seconds made now
function BusyProbe.new(class: Class, bins: Bins, seconds: number, startClock: number): Probe
	local width: number = bins.width
	local count: number = bins.bins
	local kept: number = math.max(math.ceil(seconds), 1)

	return {
		afterStart = class.new(width, count),
		simulation = class.new(width, count),
		afterSimulation = class.new(width, count),
		afterHeartbeat = class.new(width, count),
		idle = class.new(width, count),
		sum = class.new(width, count),
		frame = class.new(width, count),
		delta = class.new(width, count),
		sums = table.create(kept, 0),
		counts = table.create(kept, 0),
		startClock = startClock,
		lastStart = 0,
		frames = 0,
		odd = 0,
		late = 0,
		spilled = 0,
		uncovered = 0,
		aFirst = 0,
		before = 0,
	}
end

--[[
    Closes a frame with the next frame's start. It is odd unless each
    handler ran once, its stamps to the Heartbeat exit are set and in order
    and its start moved on; then late, spilled or uncovered, each counted
--]]

function BusyProbe.add(probe: Probe, frame: Frame, nextStart: number)
	local start: number = frame.start
	local exit: number = frame.heartbeat
	local finish: number = frame.finish
	local last: number = probe.lastStart
	probe.lastStart = start

	local once: boolean = frame.preAnimations == 1 and frame.postSimulations == 1 and frame.heartbeats == PAIR_RUNS
	local ordered: boolean = start > 0
		and start <= frame.preSimulation
		and frame.preSimulation <= frame.postSimulation
		and frame.postSimulation <= exit
		and exit <= nextStart

	if not once or not ordered or start == last then
		probe.odd += 1
		return
	end

	local late: boolean = finish < exit
	local spilled: boolean = finish > nextStart
	local uncovered: boolean = frame.stamped < exit

	probe.late += late and 1 or 0
	probe.spilled += spilled and 1 or 0
	probe.uncovered += uncovered and 1 or 0

	if late or spilled or uncovered then
		return
	end

	local busyMs: number = (finish - start) * MILLISECONDS_PER_SECOND

	probe.afterStart:add((frame.preSimulation - start) * MILLISECONDS_PER_SECOND)
	probe.simulation:add((frame.postSimulation - frame.preSimulation) * MILLISECONDS_PER_SECOND)
	probe.afterSimulation:add((exit - frame.postSimulation) * MILLISECONDS_PER_SECOND)
	probe.afterHeartbeat:add((finish - exit) * MILLISECONDS_PER_SECOND)
	probe.idle:add((nextStart - finish) * MILLISECONDS_PER_SECOND)
	probe.sum:add(busyMs)
	probe.frame:add((nextStart - start) * MILLISECONDS_PER_SECOND)
	probe.delta:add(frame.deltaTime * MILLISECONDS_PER_SECOND)

	-- A frame closing past the window's last second, as its wait runs over, counts in the last
	local second: number = math.clamp(math.floor(nextStart - probe.startClock) + 1, 1, #probe.sums)
	probe.sums[second] += busyMs
	probe.counts[second] += 1
	probe.frames += 1
	probe.aFirst += frame.aFirst and 1 or 0

	-- The probe's PreAnimation handler ran ahead of the limiter's, which the limiter off never does
	probe.before += frame.entered < start and 1 or 0
end

-- A gap's histogram as a summary gives it
local function gap(histogram: Histogram): Gap
	return {
		p50 = histogram:percentile(50),
		p90 = histogram:percentile(90),
		p95 = histogram:percentile(95),
		p99 = histogram:percentile(99),
		max = histogram:max(),
	}
end

-- And the sum's, the frame's and deltaTime's
local function pair(histogram: Histogram): Pair
	return { p50 = histogram:percentile(50), p99 = histogram:percentile(99) }
end

-- A window's figures, from its Heartbeats and its seconds by os.clock()
function BusyProbe.summary(probe: Probe, heartbeats: number, seconds: number): Summary
	local means: { number } = table.create(#probe.sums, 0)
	for second: number, total: number in probe.sums do
		local count: number = probe.counts[second]
		if count > 0 then
			means[second] = total / count
		end
	end

	return {
		heartbeats = heartbeats,
		seconds = seconds,
		rate = seconds > 0 and heartbeats / seconds or 0,
		frames = probe.frames,
		odd = probe.odd,
		late = probe.late,
		spilled = probe.spilled,
		uncovered = probe.uncovered,
		aFirst = probe.aFirst,
		before = probe.before,
		gapsMs = {
			afterStart = gap(probe.afterStart),
			simulation = gap(probe.simulation),
			afterSimulation = gap(probe.afterSimulation),
			afterHeartbeat = gap(probe.afterHeartbeat),
			idle = gap(probe.idle),
		},
		sumMs = pair(probe.sum),
		frameMs = pair(probe.frame),
		deltaMs = pair(probe.delta),
		perSecondMs = means,
	}
end

-- A figure to the thousandth
local function figure(value: number): string
	return string.format(FIGURE, value)
end

-- A gap's figures for the line, under its label
local function spread(label: string, figures: Gap): string
	local low: string = `p50 {figure(figures.p50)}, p90 {figure(figures.p90)}, p95 {figure(figures.p95)}`

	return `{label} ms {low}, p99 {figure(figures.p99)}, max {figure(figures.max)}`
end

-- And the sum's, the frame's or deltaTime's
local function ends(label: string, figures: Pair): string
	return `{label} ms p50 {figure(figures.p50)}, p99 {figure(figures.p99)}`
end

-- A window's counts for the line
local function counted(summary: Summary): string
	local left: string = `{summary.odd} odd, {summary.late} late, {summary.spilled} spilled`
	local order: string = `{summary.aFirst} with A first, {summary.before} entered before the start`

	return `{summary.frames} frames, {left}, {summary.uncovered} uncovered, {order}`
end

--[[
    One line of a window's figures for the Output, under its name, which
    carries its mode, from its summary or its JSON decoded. Busy's range
    runs over the seconds that closed a frame
--]]

function BusyProbe.line(name: string, summary: Summary): string
	local low: number = math.huge
	local high: number = 0

	for _, mean: number in summary.perSecondMs do
		if mean > 0 then
			low = math.min(low, mean)
			high = math.max(high, mean)
		end
	end

	low = high > 0 and low or 0

	local gaps: Gaps = summary.gapsMs
	local span: string = `{summary.heartbeats} Heartbeats in {figure(summary.seconds)} s`
	local pace: string = `{span}, {figure(summary.rate)} a second`
	local first: string = spread("start to PreSimulation", gaps.afterStart)
	local second: string = spread("PreSimulation to PostSimulation", gaps.simulation)
	local third: string = spread("PostSimulation to the Heartbeat exit", gaps.afterSimulation)
	local fourth: string = spread("the Heartbeat exit to the finish", gaps.afterHeartbeat)
	local fifth: string = spread("the finish to the next start", gaps.idle)
	local busy: string = ends("busy", summary.sumMs)
	local frame: string = ends("frame", summary.frameMs)
	local delta: string = ends("deltaTime", summary.deltaMs)
	local means: string = `busy's per-second means {figure(low)} to {figure(high)} ms`
	local gapsLine: string = `{first}; {second}; {third}; {fourth}; {fifth}`

	return `{name}: {pace}, {counted(summary)}; {gapsLine}; {busy}; {frame}; {delta}; {means}`
end

return BusyProbe
