--[[
    The hold's calibration as plain functions: a counter of Tread's ticks
    read once a frame, its line, and the judge of the Hold scenario's
    windows by the checks its settings give
--]]

--!strict
local FIGURE: string = "%.3f" -- Each figure a line prints, to the thousandth
local PLAIN: string = "plain" -- The kind of window with no spin of the scenario's
local SPIN: string = "spin" -- The kind spinning the same spin every Heartbeat
local LONGER: string = "longer" -- What a line calls the gaps past the sizes counted one by one
local LIST: string = ", " -- Between one figure and the next
local SEPARATOR: string = "; " -- Between one part of a line and the next

-- What a window's counter saw of Tread's ticks, as the window's JSON holds it
export type Ticks = {
	frames: number, -- Reads after the first, which only sets where the window starts
	ticks: number, -- Ticks seen
	gaps: { number }, -- Gaps between ticks by their Heartbeats, one count a size from 1, then every longer one
	doubled: number, -- Frames that ran two ticks or more
	dropped: number, -- Ticks dropped
	rate: number, -- Ticks a second from the first tick to the last, 0 with fewer than two or no time between them
}

-- One window's counter, fed Tick.counts() and os.clock() once a frame
export type Counter = {
	frames: number,
	ticks: number,
	gaps: { number },
	doubled: number,
	dropped: number,
	ran: number?, -- Ticks run since Tread started, at the last read, nil before the first
	startDropped: number, -- Ticks dropped since Tread started, at the first read
	tickFrame: number?, -- The frame the last tick was read at
	firstClock: number, -- os.clock() at the read that saw the first tick
	lastClock: number, -- And at the read that saw the last
}

-- The figures of the limiter's summary of a window that the checks read
export type Reading = {
	read rate: number,
	read unheld: number,
	read refused: number,
	read busyMs: { read p50: number },
	read limiterUs: { read p95: number },
}

-- One closed window as the judge takes it: its kind and spin from the settings, the limiter's summary and its ticks
export type Window = {
	kind: string,
	spinMs: number,
	summary: Reading,
	ticks: Ticks,
}

-- The lines the checks judge the windows by
export type Checks = {
	rate: number,
	rateTolerance: number,
	unheld: number,
	refused: number,
	spinToleranceMs: number,
	tickRate: number,
	tickTolerance: number,
	limiterUs: number,
}

-- One check as the judge gathers it: its name and line, every window's figures it covers and those that missed
type Check = { name: string, line: string, figures: { string }, missed: { string } }

local Hold = {}

-- A figure to the thousandth
local function figure(value: number): string
	return string.format(FIGURE, value)
end

--[[
    A counter for one window, its gaps counted size by size up to gaps
    Heartbeats with every longer one counted together. Its first read
    only sets where the window starts
--]]

function Hold.counter(gaps: number): Counter
	local sizes: number = gaps + 1 -- Each size, then the longer gaps

	return {
		frames = 0,
		ticks = 0,
		gaps = table.create(sizes, 0),
		doubled = 0,
		dropped = 0,
		ran = nil,
		startDropped = 0,
		tickFrame = nil,
		firstClock = 0,
		lastClock = 0,
	}
end

--[[
    Feeds a counter one frame's read: Tick.counts()'s ticks run and
    dropped since Tread started, and os.clock(). A read that sees a tick
    counts the frames since the last read that saw one as its gap
--]]

function Hold.read(counter: Counter, ran: number, dropped: number, clock: number)
	local last: number? = counter.ran
	counter.ran = ran

	if not last then
		counter.startDropped = dropped
		return
	end

	counter.frames += 1
	counter.dropped = dropped - counter.startDropped

	local new: number = ran - last
	if new <= 0 then
		return
	end

	counter.ticks += new
	counter.lastClock = clock

	-- A frame that ran more than one tick
	if new > 1 then
		counter.doubled += 1
	end

	local previous: number? = counter.tickFrame
	counter.tickFrame = counter.frames

	if not previous then
		counter.firstClock = clock
		return
	end

	local gaps: { number } = counter.gaps
	local size: number = math.min(counter.frames - previous, #gaps)
	gaps[size] += 1
end

--[[
    A counter's figures, its rate the ticks after the first over the time
    from the read that saw the first tick to the one that saw the last
--]]

function Hold.ticks(counter: Counter): Ticks
	local span: number = counter.lastClock - counter.firstClock
	local timed: boolean = counter.ticks > 1 and span > 0

	return {
		frames = counter.frames,
		ticks = counter.ticks,
		gaps = counter.gaps,
		doubled = counter.doubled,
		dropped = counter.dropped,
		rate = timed and (counter.ticks - 1) / span or 0,
	}
end

--[[
    One line of a window's ticks for the Output: its ticks, frames and
    rate, its gaps by size, and its frames that ran two ticks or more and
    its ticks dropped
--]]

function Hold.line(ticks: Ticks): string
	local sizes: { string } = {}
	for size: number, count: number in ticks.gaps do
		local label: string = size < #ticks.gaps and `{size}` or LONGER
		table.insert(sizes, `{label}: {count}`)
	end

	local pace: string = `{ticks.ticks} ticks in {ticks.frames} frames, {figure(ticks.rate)} a second first to last`
	local gaps: string = `Heartbeats between ticks {table.concat(sizes, LIST)}`
	local extra: string = `{ticks.doubled} frames ran two or more, {ticks.dropped} dropped`

	return `{pace}; {gaps}; {extra}`
end

-- A check with its name and line, its figures still to gather
local function check(name: string, line: string): Check
	return { name = name, line = line, figures = {}, missed = {} }
end

-- Notes one window's figures under a check, and as missed when the window missed it
local function note(into: Check, held: boolean, figures: string)
	table.insert(into.figures, figures)

	if not held then
		table.insert(into.missed, figures)
	end
end

--[[
    Judges the hold by its closed windows: check 1, each plain window's
    Heartbeats a second, unheld and refused; check 2, each spin window's busy p50
    against the plain windows' mean plus its spin; check 4, each plain
    window's ticks; check 6, every window's limiter time. It passes when
    all four hold, naming each with its figures, and otherwise names only
    the checks that missed, with the figures that missed
--]]

function Hold.judge(windows: { Window }, checks: Checks): (boolean, string)
	local plain: number = 0
	local busyMs: number = 0

	for _, window: Window in windows do
		if window.kind == PLAIN then
			plain += 1
			busyMs += window.summary.busyMs.p50
		end
	end

	if plain == 0 then
		return false, "no plain window to judge the hold by"
	end

	local mean: number = busyMs / plain
	local rates: string = `{checks.rate} ± {checks.rateTolerance} Heartbeats a second`
	local spins: string = `within {checks.spinToleranceMs} ms of the plain windows' mean {figure(mean)} ms`
	local ticked: string = `{checks.tickRate} ± {checks.tickTolerance} ticks a second`

	local most: string = `at most {checks.unheld} unheld and {checks.refused} refused`
	local heartbeats: Check = check("check 1", `plain windows at {rates} with {most}`)
	local spun: Check = check("check 2", `spin windows' busy p50 {spins} plus the spin`)
	local tick: Check = check("check 4", `plain windows at {ticked} with none doubled or dropped`)
	local own: Check = check("check 6", `every window's limiter p95 under {checks.limiterUs} µs`)

	for index: number, window: Window in windows do
		local summary: Reading = window.summary
		local at: string = `window {index} at`

		if window.kind == PLAIN then
			local rate: number = summary.rate
			local near: boolean = math.abs(rate - checks.rate) <= checks.rateTolerance
			local steady: boolean = near and summary.unheld <= checks.unheld and summary.refused <= checks.refused
			note(heartbeats, steady, `{at} {figure(rate)} with {summary.unheld} unheld and {summary.refused} refused`)

			local ticks: Ticks = window.ticks
			local paced: boolean = math.abs(ticks.rate - checks.tickRate) <= checks.tickTolerance
			local even: boolean = paced and ticks.doubled == 0 and ticks.dropped == 0
			note(tick, even, `{at} {figure(ticks.rate)} with {ticks.doubled} doubled and {ticks.dropped} dropped`)
		elseif window.kind == SPIN then
			local p50: number = summary.busyMs.p50
			local expected: number = mean + window.spinMs
			local close: boolean = math.abs(p50 - expected) <= checks.spinToleranceMs
			note(spun, close, `{at} {figure(p50)} ms against {figure(expected)}`)
		end

		local p95: number = summary.limiterUs.p95
		note(own, p95 < checks.limiterUs, `{at} {figure(p95)}`)
	end

	local held: { string } = {}
	local missed: { string } = {}

	for _, judged: Check in { heartbeats, spun, tick, own } do
		if #judged.missed > 0 then
			table.insert(missed, `{judged.name} missed, {judged.line}: {table.concat(judged.missed, LIST)}`)
		else
			table.insert(held, `{judged.name} held, {judged.line}: {table.concat(judged.figures, LIST)}`)
		end
	end

	if #missed > 0 then
		return false, table.concat(missed, SEPARATOR)
	end

	return true, table.concat(held, SEPARATOR)
end

return Hold
