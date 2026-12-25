--[[
    One made-up session's saved text as the harness prints it: G1Walks, three
    seeds of S3Npcs, a G5 and a G8, whose panel report has no floors line,
    each figure with a value of its own
--]]

--!strict
local Report = require("../DevStep/Report")

local SEPARATOR: string = "; " -- Between the parts of one line
local COMMA: string = ", " -- Between the clauses of one part
local NEWLINE: string = "\n"
local FIRST: number = 1 -- The first seed, and the only one of G5 and G8 here
local LOOP: number = 9.5 -- µs
local WORK: { number } = { 13.665, 13.936, 13.648 } -- S3Npcs' tick work p50 by seed, ms
local RECORDS: number = 1427.1 -- A relay run's
local AVERAGE: number = 20.58 -- G1Walks' step, µs
local LOGGED: string = "2026-01-01T00:00:00.000Z,1424.577759,1320,6,Info [FLog::CreatorOutput] "

-- What takes the place of the shared report's own text, so no figure the script reads is 0
local SWAPS: { { string } } = {
	{ "0 records cut over", "3 records cut over" },
	{ "0 relay ticks skipped", "5 relay ticks skipped" },
	{ "0 rounds dropped; upstream", "2 rounds dropped; upstream" },
	{ "antiEspFailOpens 0.000/0.000/0.000", "antiEspFailOpens 53.000/116.000/148.000" },
	{ "players 150.000", "npcsWaited 79.000/115.000/130.000; ownerMismatches 7.125/8.250/9.375; players 150.000" },
}

local CLIENT_COST: { string } = {
	"probe: ClientCost 1: Player1 on mouse: 7249 frames",
	"FPS p10 56.8",
	"rigs drawn p50 149",
	"remote ms p50/p95/p99 2.504/2.987/3.389 against 3 ms",
	"frame ms p50/p95/p99/max 16.681/17.920/18.379/21.382",
	"remote ms max 4.095",
	"remote parts ms p50/p95/p99 pose 0.301/0.418/0.645",
	"draw 1.312/1.580/1.770",
	"receive 0.000/0.055/0.073",
	"layer 0.668/1.041/1.158",
	"rest 0.177/0.251/0.331",
	"simulation steps a frame p50 1",
	"max 1",
	"2416 frames with a relay block at remote ms p95 2.999 and frame ms p95 18.042",
	"4833 without at 2.984 and 17.818",
	"native loop µs a pass of 1024 B p50 10.350",
	"interpreted 10.350",
	"interpreted/native 1.00",
}

local LATE_REVEALS: { string } = {
	"probe: G8: 9 viewers (1 real) over 1.50 viewer-hours",
	"body lenient 157 (104.63 a viewer-hour), strict 430 (286.56 a viewer-hour)",
	"real players alone body lenient 16 (95.96), strict 31 (185.93) a viewer-hour",
	"every seed so far body lenient 105.63, strict 287.56 a viewer-hour",
	"hull lenient 1376 (917.00 a viewer-hour), strict 1591 (1060.28 a viewer-hour)",
	"real players alone hull lenient 117 (701.74), strict 131 (785.71) a viewer-hour",
	"every seed so far hull lenient 918.00, strict 1061.28 a viewer-hour",
	"hull only lenient 1318 (878.35 a viewer-hour), strict 1469 (978.98 a viewer-hour)",
	"real players alone hull only lenient 116 (695.75), strict 129 (773.72) a viewer-hour",
	"every seed so far hull only lenient 879.35, strict 979.98 a viewer-hour",
	"antiEsp p95 reads p95 1.983 ms, worst 1.987 ms",
}

export type Options = {
	loop: number?, -- Every calibration's native loop p50, µs
	work: { number }?, -- S3Npcs' tick work p50 by seed, ms
	records: number?, -- A relay run's in every seed of every load
	average: number?, -- G1Walks' step, µs
	logged: boolean?, -- Whether each line follows the prefix of Studio's own log
	bytes: number?, -- Where each line is cut, as Studio's own log cuts one at 951
	without: string?, -- Leaves out each line that holds it
}

-- The text with its first copy of some words swapped, stopping when the shared report no longer has them
local function swap(text: string, from: string, to: string): string
	local first: number?, last: number? = string.find(text, from, 1, true)
	assert(first and last, `The shared report no longer prints "{from}"`)

	return `{string.sub(text, 1, first - 1)}{to}{string.sub(text, last + 1)}`
end

-- A figure as the harness prints it
local function shown(value: number): string
	return string.format("%.3f", value)
end

--[[
    One seed's lines from the shared report, its calibration kept for the
    first alone, with one of the window's reads, a second group of bots, the
    NPCs' group and any probe's line
--]]

local function seedLines(load: string, seed: number, work: number, options: Options, probe: string?): { string }
	local text: string = table.concat(Report.half(load), NEWLINE)
	for _, pair: { string } in SWAPS do
		text = swap(text, pair[1], pair[2])
	end

	text = swap(text, "13.310/", `{shown(options.loop or LOOP)}/`)
	text = swap(text, "12.687/", `{shown(work)}/`)
	text = swap(text, "1427.100/", `{shown(options.records or RECORDS)}/`)
	text = string.gsub(text, "seed 1", `seed {seed}`)

	local label: string = `Bots {load} seed {seed}`
	local lines: { string } = string.split(text, NEWLINE)
	local summary: string = table.remove(lines) :: string

	table.insert(lines, 4, `{label} second 1: real players 1, viewers \{"Player1":5980}, stats \{"ticks":20}`)
	table.insert(lines, `{label} group map: 89 bots, 268594 OwnerStates heard, 268663 Moves sent`)
	table.insert(lines, `{label} group npcs: 32 NPCs, 32 awake, moved 187.27 studs on average`)

	if probe then
		table.insert(lines, `{label} {probe}`)
	end

	table.insert(lines, summary)

	-- A load calibrates once, before its first seed
	if seed > FIRST then
		table.remove(lines, 1)
	end

	return lines
end

-- G1Walks' lines, its step timed over every step and again over those on the ground
local function walkLines(options: Options): { string }
	local loop: string = shown(options.loop or LOOP)
	local average: string = string.format("%.2f", options.average or AVERAGE)
	local all: string = `average {average} µs, p50/p95/p99/max 16.70/30.40/97.00/1491.10 µs over 200000 steps`
	local ground: string = "average 21.74 µs, p50/p95/p99/max 17.70/31.30/100.60/1491.10 µs"

	return {
		"G1Walks: Studio, place version 294, job none, 1 real players in",
		`G1Walks calibration before: native loop µs a pass of 1024 B p50/p95 {loop}/13.010`,
		`G1Walks steps on terrain: {all}; over the 158753 of them on the ground, {ground}`,
		`G1Walks calibration after: native loop µs a pass of 1024 B p50/p95 {loop}/12.300`,
	}
end

return function (options: Options): string
	local lines: { string } = walkLines(options)
	local work: { number } = options.work or WORK

	for seed: number, time: number in work do
		for _, line: string in seedLines("S3Npcs", seed, time, options) do
			table.insert(lines, line)
		end
	end

	for _, line: string in seedLines("G5", FIRST, WORK[FIRST], options, table.concat(CLIENT_COST, COMMA)) do
		table.insert(lines, line)
	end

	for _, line: string in seedLines("G8", FIRST, WORK[FIRST], options, table.concat(LATE_REVEALS, SEPARATOR)) do
		if not string.find(line, "G8 seed 1 floors", 1, true) then
			table.insert(lines, line)
		end
	end

	local printed: { string } = {}
	for _, line: string in lines do
		local without: string? = options.without
		if without and string.find(line, without, 1, true) then
			continue
		end

		local kept: string = string.sub(line, 1, options.bytes or #line)
		table.insert(printed, options.logged and `{LOGGED}{kept}` or kept)
	end

	return table.concat(printed, NEWLINE)
end
