--[[
    The run's eight lines word for word: averages and nearest-rank
    percentiles over the timed steps and those on the ground throughout, the
    starts and the terrain probe, and a run whose every drop cast missed
--]]

--!strict
local Harness = require("../../Fixtures/DevG1/Harness")

local MICROSECOND: number = 1e-6 -- Seconds, which the samples are kept in
local SAMPLES: number = 100 -- 1 to 100 µs, shuffled
local GROUND: number = 50 -- 1 to 50 µs, shuffled
local SHUFFLE: number = 37 -- Coprime with both counts, so k times it wraps through every place once

local ISLAND: string = "land (-2048.00, -48.13, -7448.00) to (2048.00, 264.42, -3352.00)"
local TIMED_BODY: string = "Step.advance timed alone, one body and no other"
local TIMED_SETTINGS: string = "on the dev shared table's step settings and rules at 20 Hz"
local TIMED_CASTS: string = "engine casts over Workspace.Terrain alone and no water"
local TIMED_NATIVE: string = "every src/Step module it runs under --!native and the dev rules without it"
local TIMED: string = `{TIMED_BODY}, {TIMED_SETTINGS}, {TIMED_CASTS}, {TIMED_NATIVE}`
local CLAUSE: string = "against G1's 25 µs average and 60 µs p99"

-- 1 to count microseconds in seconds, in a fixed order that is not sorted
local function shuffled(count: number): { number }
	local samples: { number } = {}
	for place: number = 1, count do
		samples[place] = (place * SHUFFLE % count + 1) * MICROSECOND
	end

	return samples
end

-- Why a line is not what it should be, or nil
local function differs(lines: { string }, index: number, want: string): string?
	if lines[index] ~= want then
		return `Line {index} read\n{lines[index]}\nnot\n{want}`
	end

	return nil
end

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local G1: any = loaded.G1
	local context: any = {
		shared = { rates = { simulation = 20 } },
		config = loaded.config,
		low = vector.create(-2048, -48.13, -7448),
		high = vector.create(2048, 264.42, -3352),
	}

	local report: any = {
		studio = true,
		version = 42,
		job = "",
		players = 1,
		cells = 54308926,
		before = "the line before",
		after = "the line after",
		seconds = 61.24,
		heartbeats = 3600,
	}

	-- 1) A run with every count set and a probe that found the ground and saw terrain
	local figures: any = G1.figures()
	figures.draws, figures.started, figures.noGround, figures.sea = 12, 10, 1, 1
	figures.probe = { feet = 10 / 512, rest = 0, sees = true }
	figures.samples, figures.ground = shuffled(SAMPLES), shuffled(GROUND)
	figures.grounded, figures.under, figures.outside, figures.early = 90, 3, 7, 1
	figures.stepEnds = { checked = 107, overlaps = 2, sunk = 4, deep = 1 }
	figures.walkEnds = { checked = 10, overlaps = 1, sunk = 1, deep = 0 }
	figures.deepest, figures.reports = 20 / 512, 1

	local island: string = `G1Walks island: 54308926 terrain cells, {ISLAND}`
	local started: string = "10 walks started from 12 draws, 1 found no ground, 1 under the sea line at 0 studs"
	local held: string = "0 stuck at the start, 0 not on the ground after 10 steps"
	local rest: string = "the step's rest found ground 0.0195 studs under its feet"
	local seen: string = "the exact overlap query, the hull sunk 2 studs, sees terrain"
	local steps: string = "G1Walks steps on terrain: average 50.50 µs"
	local spread: string = "p50/p95/p99/max 50.00/95.00/99.00/100.00 µs over 100 steps"
	local ending: string = "90 ending on the ground and 10 off it, 3 with the feet under the sea line"
	local grounded: string = "over the 50 of them that started and ended on the ground"
	local groundedSpread: string = "average 25.50 µs, p50/p95/p99/max 25.00/48.00/50.00/50.00 µs"
	local ends: string = "G1Walks end positions inside geometry"
	local endsOverlap: string = "2 of 107 step ends and 1 of 10 walk ends by the exact overlap query"
	local endsUnder: string = "4 step ends and 1 walk ends under the rest height"
	local endsSkin: string = "1 and 0 of them past the 0.02-stud skin, deepest 0.0391 studs"

	local lines: { string } = G1.lines(figures, context, report)
	local wants: { string } = {
		`G1Walks: Studio, place version 42, job none, 1 real players in; {TIMED}; seed 1, 10000 walks of 20 steps in a row`,
		"G1Walks calibration before: the line before",
		`{island}; {started}, {held}; {rest}, and {seen}`,
		`{steps}, {spread}, {ending}; {grounded}, {groundedSpread}; {CLAUSE}`,
		"G1Walks steps left out: 7 began outside the island's box on X or Z; 1 walks ended early at a play edge or outside the height range",
		`{ends}: {endsOverlap}; {endsUnder}, {endsSkin}; 1 stuck reports from the step`,
		"G1Walks calibration after: the line after",
		"G1Walks finished in 61.2 s, 3600 Heartbeats waited",
	}

	if #lines ~= #wants then
		return false, `The run printed {#lines} lines, not {#wants}`
	end

	for index: number, want: string in wants do
		local failure: string? = differs(lines, index, want)
		if failure then
			return false, failure
		end
	end

	-- 2) A live server's, with a probe whose rest found nothing and whose sunk hull read clear
	local live: any = table.clone(report)
	live.studio, live.job = false, "job-1"
	figures.samples, figures.ground = shuffled(SAMPLES), shuffled(GROUND)
	figures.probe = { feet = 10 / 512, rest = nil, sees = false }

	local liveHead: string = "G1Walks: a live server, place version 42, job job-1, 1 real players in"
	local noRest: string = "the step's rest found no ground under the first start's hull"
	local unseen: string = "the exact overlap query, the hull sunk 2 studs, does not see terrain"

	local liveLines: { string } = G1.lines(figures, context, live)
	local failure: string? = differs(liveLines, 1, `{liveHead}; {TIMED}; seed 1, 10000 walks of 20 steps in a row`)
		or differs(liveLines, 3, `{island}; {started}, {held}; {noRest}, and {unseen}`)

	if failure then
		return false, failure
	end

	-- 3) A run whose every drop cast missed, so no walk started and nothing was timed
	local missed: any = G1.figures()
	missed.draws, missed.noGround = 12, 12

	local none: string = "0 walks started from 12 draws, 12 found no ground, 0 under the sea line at 0 studs"
	local unasked: string = "so the step's rest and the exact overlap query were never asked of terrain"
	local casts: string = "every one of the 12 drop casts found no ground over the 54308926 cells"
	local swept: string = "so the step's sweep, an engine Blockcast, met no terrain anywhere it was cast"
	local untimed: string = "G1Walks steps on terrain: no average or percentiles over 0 steps"
	local noEnding: string = "0 ending on the ground and 0 off it, 0 with the feet under the sea line"
	local noneGrounded: string = "over the 0 of them that started and ended on the ground, no average or percentiles"

	local missedLines: { string } = G1.lines(missed, context, report)
	failure = differs(missedLines, 3, `{island}; {none}, {held}; no walk started, {unasked}; {casts}, {swept}`)
		or differs(missedLines, 4, `{untimed}, {noEnding}; {noneGrounded}; {CLAUSE}`)

	if failure then
		return false, failure
	end

	return true, nil
end
