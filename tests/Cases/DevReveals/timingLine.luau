--[[
    The reveal timing line splits the reveals near and far of the radius,
    counts each by reason and status, gives the nearest-rank p50, p95 and
    max of every figure, and brackets the clock offset, within its widths
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")

local RADIUS: number = 250 -- Studs, the dev place's antiEsp.nearRadius
local INTERVAL: number = 0.05 -- Seconds a relay tick, at the dev place's 20 a second
local SEEN: number = 1000 -- The tick every reveal below was seen on
local HALF: string = "G8/booted" -- The longest name a run gives the probe
local WITH_BYTES: number = 1400 -- The most the widest line may hold with the always-sent samples
local WITHOUT_BYTES: number = 1100 -- And without them
local EACH: number = 334 -- The widest window's reveals of each reason under each status in each group, four digits a count
local SAMPLES: number = 1000 -- Its always-sent samples in each group
local WIDEST: number = -99999 -- Every ms figure of the widest window
local FARTHEST: number = 1000 -- Every studs figure of the widest window
local MOST: number = 9999 -- Its real players, its reports each way and its draws past the ring
local ROUNDS: number = 0.1 -- Milliseconds the widest bracket's bounds stand apart, less than whole ms round away
local MILLISECONDS: number = 1000

-- Every reason a G8 reveal can carry: its clear's, or Hold, the sent verdict on its own tick with no clear since its
-- last Hidden. Teammate, the other sent one, needs a team, which G8's groups never set
local REASONS: { string } = { "Clear", "FailOpen", "Hold" }

-- A timed reveal's figures, six in ms then two in studs, the last left out for one past the ring
type Figures = { number }

-- The known answer, worked out from the reveals and samples below by nearest rank
local NEAR_COUNTS: string = "near 3 (Clear 2, FailOpen 1): 3 timed, 0 never seen, 0 undrawn, 0 unreported"
local NEAR_SENDS: string =
	"ms p50/p95/max seen to verdict 10/100/100, verdict to send 20/60/60, send to arrival 42/50/50"
local NEAR_DRAWS: string = "arrival to draw 20/40/40, seen to draw 110/176/176, on-screen late 0/25/25"
local NEAR_STUDS: string = "studs p50/p95/max from seen 3.0/5.0/5.0, from server at draw 4.0/6.8/6.8"
local NEAR: string = `{NEAR_COUNTS}: {NEAR_SENDS}, {NEAR_DRAWS}, {NEAR_STUDS}`
local FAR_COUNTS: string = "far 4 (Clear 2, FailOpen 1, Hold 1): 1 timed, 1 never seen, 1 undrawn, 1 unreported"
local FAR_SENDS: string = "ms p50/p95/max seen to verdict 5/5/5, verdict to send 15/15/15, send to arrival 25/25/25"
local FAR_DRAWS: string = "arrival to draw 35/35/35, seen to draw 90/90/90, on-screen late -50/-50/-50"
local FAR_STUDS: string = "studs p50/p95/max from seen 2.5/2.5/2.5, from server at draw -/-/-"
local FAR: string = `{FAR_COUNTS}: {FAR_SENDS}, {FAR_DRAWS}, {FAR_STUDS}`
local SAMPLED_NEAR: string =
	"always sent near 2: ms lag 40/60/60, studs from render tick 0.5/1.5/1.5, from server at draw 1.0/2.0/2.0"
local SAMPLED_FAR: string = "always sent far 0: ms lag -/-/-, studs from render tick -/-/-, from server at draw -/-/-"
local SAMPLED: string = `{SAMPLED_NEAR}; {SAMPLED_FAR}`
local CLOCK_LEGS: string = "legs against seen to draw ms p95 10"
local CLOCK_PAST: string = "1 past the ring"
local CLOCK: string = `clock offset ms 12 to 8 crossed from 7 up and 4 down, {CLOCK_LEGS}, {CLOCK_PAST}`
local UNCROSSED: string = `clock offset ms 12 to 20 from 7 up and 4 down, {CLOCK_LEGS}, {CLOCK_PAST}`
local TAIL: string = "near within 250 studs at the reveal"
local HEAD: string = "G8 reveal timing, real players 1: "
local LINE: string = `{HEAD}{NEAR}; {FAR}; {SAMPLED}; {CLOCK}; {TAIL}`
local OPEN_LINE: string = `{HEAD}{NEAR}; {FAR}; {SAMPLED}; {UNCROSSED}; {TAIL}`
local BARE_LINE: string = `{HEAD}{NEAR}; {FAR}; {CLOCK}; {TAIL}`

local NO_COUNTS: string = "0 timed, 0 never seen, 0 undrawn, 0 unreported"
local NO_SENDS: string = "ms p50/p95/max seen to verdict -/-/-, verdict to send -/-/-, send to arrival -/-/-"
local NO_DRAWS: string = "arrival to draw -/-/-, seen to draw -/-/-, on-screen late -/-/-"
local NO_STUDS: string = "studs p50/p95/max from seen -/-/-, from server at draw -/-/-"
local NO_FIGURES: string = `{NO_COUNTS}: {NO_SENDS}, {NO_DRAWS}, {NO_STUDS}`
local NO_SAMPLES: string = "ms lag -/-/-, studs from render tick -/-/-, from server at draw -/-/-"
local EMPTY_FIGURES: string = `near 0: {NO_FIGURES}; far 0: {NO_FIGURES}`
local EMPTY_SAMPLES: string = `always sent near 0: {NO_SAMPLES}; always sent far 0: {NO_SAMPLES}`
local EMPTY_CLOCK: string =
	"clock offset ms - to - from 0 up and 0 down, legs against seen to draw ms p95 -, 0 past the ring"
local EMPTY: string = `G8 reveal timing, real players 0: {EMPTY_FIGURES}; {EMPTY_SAMPLES}; {EMPTY_CLOCK}; {TAIL}`

--[[
    A reveal sent at a distance under a reason, its status by its report,
    seen or not, and when timed its figures: seen to verdict, verdict to
    send, send to arrival, arrival to draw, seen to draw and on-screen
    late in ms, then from seen and at the draw in studs
--]]

local function reveal(distance: number, reason: string, seen: boolean, report: string?, figures: Figures?): any
	local made: { [string]: any } = {
		slot = 1,
		id = 4097,
		tick = SEEN + 2,
		sentAt = 0,
		sentShared = 0,
		distance = distance,
		cleared = SEEN + 2,
		clearedAt = 0,
		reason = reason,
		seen = seen and SEEN or nil,
		seenAt = 0,
		seenShared = 0,
		seenX = 0,
		seenZ = 0,
		seeking = 0,
		report = report,
		arrived = 0,
		drawn = 0,
		waited = 0,
		render = 0,
		x = 0,
		z = 0,
		drawX = nil,
		drawZ = nil,
	}

	-- From clocks at 0 when seen, so each figure is the clocks it sets in ms, the root moving along X alone
	if figures then
		local fromSeen: number = figures[7]
		local atDraw: number? = figures[8]

		made.clearedAt = figures[1] / MILLISECONDS
		made.sentAt = made.clearedAt + figures[2] / MILLISECONDS
		made.arrived = figures[3] / MILLISECONDS
		made.waited = figures[4] / MILLISECONDS
		made.drawn = figures[5] / MILLISECONDS
		made.render = SEEN + figures[6] / (INTERVAL * MILLISECONDS)
		made.x = fromSeen

		if atDraw then
			made.drawX = fromSeen - atDraw
			made.drawZ = 0
		end
	end

	return made
end

-- A window's timing: near at the radius, near inside it and far just past it, every status, and the samples
local function window(Reveals: any): any
	local timing: any = Reveals.timing(RADIUS, INTERVAL, true)
	timing.players = 1

	for _, made: any in
		{
			reveal(RADIUS, "Clear", true, "Drawn", { 100, 18, 42, 16, 176, -30, 5, 6.78 }),
			reveal(100, "FailOpen", true, "Drawn", { 10, 20, 30, 40, 110, 0, 1, 2 }),
			reveal(50, "Clear", true, "Drawn", { -50, 60, 50, 20, 80, 25, 3, 4 }),
			reveal(RADIUS + 0.01, "Hold", false, "Drawn", nil),
			reveal(400, "Clear", true, nil, nil),
			reveal(500, "Clear", true, "Undrawn", nil),
			reveal(600, "FailOpen", true, "Drawn", { 5, 15, 25, 35, 90, -50, 2.5 }),
		}
	do
		table.insert(timing.reveals, made)
	end

	table.insert(timing.samples, { near = true, lag = 60, fromRender = 1.5, atDraw = 2 })
	table.insert(timing.samples, { near = true, lag = 40, fromRender = 0.5, atDraw = 1 })

	timing.lo = 0.012
	timing.ups = 7
	timing.hi = 0.008
	timing.downs = 4
	timing.past = 1

	return timing
end

-- The widest window: four-digit counts everywhere, every ms figure at WIDEST, every studs figure at FARTHEST
local function widest(Reveals: any, baseline: boolean): any
	local timing: any = Reveals.timing(RADIUS, INTERVAL, baseline)
	local figures: Figures = { WIDEST, WIDEST, WIDEST, WIDEST, WIDEST, WIDEST, FARTHEST, FARTHEST }

	for _, distance: number in { RADIUS, RADIUS * 2 } do
		for _, reason: string in REASONS do
			for _ = 1, EACH do
				table.insert(timing.reveals, reveal(distance, reason, true, "Drawn", figures))
				table.insert(timing.reveals, reveal(distance, reason, false, nil, nil))
				table.insert(timing.reveals, reveal(distance, reason, true, "Undrawn", nil))
				table.insert(timing.reveals, reveal(distance, reason, true, nil, nil))
			end
		end

		for _ = 1, SAMPLES do
			local sampled: any = { near = distance <= RADIUS, lag = WIDEST, fromRender = FARTHEST, atDraw = FARTHEST }
			table.insert(timing.samples, sampled)
		end
	end

	-- Its lower bound past its upper one by less than rounds apart, so both print at WIDEST and it reads crossed
	timing.lo = (WIDEST + ROUNDS) / MILLISECONDS
	timing.hi = WIDEST / MILLISECONDS
	timing.players = MOST
	timing.ups = MOST
	timing.downs = MOST
	timing.past = MOST

	return timing
end

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local server: any = loaded.game:GetService("ServerScriptService").Server
	local Reveals: any = loaded.require(server.Reveals)
	local dropped: { string } = loaded.require(server.Config.Live).dropped

	-- 1) Near at the radius and far just past it, each status and reason, the samples, and a crossed bracket
	local line: string = Reveals.timingLine(window(Reveals))
	if line ~= LINE then
		return false, `The line read "{line}", not "{LINE}"`
	end

	-- 2) A bracket whose lower bound stays under its upper one reads open
	local open: any = window(Reveals)
	open.hi = 0.02
	local openLine: string = Reveals.timingLine(open)
	if openLine ~= OPEN_LINE then
		return false, `With the offset under its upper bound the line read "{openLine}", not "{OPEN_LINE}"`
	end

	-- 3) Without the baseline the always-sent groups are left out
	local bare: any = window(Reveals)
	bare.baseline = false
	local bareLine: string = Reveals.timingLine(bare)
	if bareLine ~= BARE_LINE then
		return false, `Without the baseline the line read "{bareLine}", not "{BARE_LINE}"`
	end

	-- 4) A window with nothing in it, and the same under a half's name
	local empty: string = Reveals.timingLine(Reveals.timing(RADIUS, INTERVAL, true))
	local named: string = Reveals.timingLine(window(Reveals), HALF)
	if empty ~= EMPTY then
		return false, `An empty window's line read "{empty}", not "{EMPTY}"`
	elseif named ~= `{HALF}{string.sub(LINE, 3)}` then
		return false, `Named {HALF}, the line read "{named}"`
	end

	-- 5) At its widest it holds at most WITH_BYTES with the samples and WITHOUT_BYTES without them
	local wide: string = Reveals.timingLine(widest(Reveals, true), HALF)
	local narrow: string = Reveals.timingLine(widest(Reveals, false), HALF)
	local triple: string = `{WIDEST}/{WIDEST}/{WIDEST}`
	local unseen: string = `{EACH * #REASONS} never seen`
	if not string.find(wide, triple, 1, true) or not string.find(wide, unseen, 1, true) then
		return false, `The widest line printed no figure at {WIDEST} or no status at four digits: "{wide}"`
	elseif #wide > WITH_BYTES then
		return false, `The widest line held {#wide} B, more than {WITH_BYTES}: "{wide}"`
	elseif #narrow > WITHOUT_BYTES then
		return false, `The widest line without the samples held {#narrow} B, more than {WITHOUT_BYTES}: "{narrow}"`
	end

	-- 6) No line the live report keeps matches a pattern it drops
	for _, kept: string in { line, openLine, bareLine, empty, named, wide, narrow } do
		for _, pattern: string in dropped do
			if string.find(kept, pattern) then
				return false, `The line "{string.sub(kept, 1, 60)}..." matched the dropped pattern {pattern}`
			end
		end
	end

	return true, nil
end
