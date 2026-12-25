--[[
    A new build is judged against an old one only past the noise its own four
    sessions show and in every seed, with moved work named beside a verdict,
    and not at all when a session lacks the figure or the PC's speed moved
--]]

--!strict
local Judge = require("../../../.lune/compare/Judge")
local Read = require("../../../.lune/compare/Read")
local Run = require("../../Fixtures/Compare/Run")

local RECORDS: number = 1427.1 -- The fixture's
local FEWER: number = 0.85 -- The share of them a new build sends 15% down
local AVERAGES: { number } = { 20.5, 17.9, 18.1, 20.7 } -- G1Walks' step in an old, two new and an old session, µs
local ORDER: { string } = { "S3Npcs", "G5", "G8", "G1Walks", "S1", "S9" } -- The loads as a table lists them
local LEEWAY: number = 1e-9 -- How far a mean may round from the figure written here
local FAST_LOOPS: { number } = { 9.66, 9.47, 10.5, 14.315, 9.4 } -- Their median is 9.66
local AT_LINE: { number } = { 10.5 } -- The slowest loop that is still fast
local PAST_LINE: { number } = { 10.51 }
local SLOW_LOOPS: { number } = { 14.315 }

-- S3Npcs' tick work by seed, 0.8 ms up on the fixture's own in all three, then with the third 0.2 ms down or unmoved
local UP: { number } = { 14.465, 14.736, 14.448 }
local REVERSED: { number } = { 14.465, 14.736, 13.448 }
local UNMOVED: { number } = { 14.465, 14.736, 13.648 }
local OLD_WORK: number = 13.665 -- The fixture's median
local NEW_WORK: number = 14.465
local CHANGE: number = 0.8
local LEAST: number = 0.02 -- The least noise, as a share of the old value

-- One loop a session, in the order old, new, new, old, and whether the two builds can be compared
type Pace = { loops: { number }, comparable: boolean }

-- A tenth apart is the line, whichever build ran on the slower PC
local PACES: { Pace } = {
	{ loops = { 9.5, 10.4, 10.4, 9.5 }, comparable = true },
	{ loops = { 9.5, 10.6, 10.6, 9.5 }, comparable = false },
	{ loops = { 13.5, 9.5, 9.5, 13.5 }, comparable = false },
	-- Four of their own, which come back in the order given
	{ loops = { 9.1, 9.2, 9.3, 9.4 }, comparable = true },
}

-- One figure with a value a session, in the order old, new, new, old, and what it should read
type Single = { figure: string, values: { number }, verdict: string, work: string? }

local SINGLES: { Single } = {
	-- Within the 0.2 ms a spiky figure is allowed though past 2%, then past it though within 2%
	{ figure = "Heartbeat p95", values = { 5, 5.15, 5.15, 5 }, verdict = "NOISE" },
	{ figure = "remote p95", values = { 20, 20.3, 20.3, 20 }, verdict = "REAL worse" },
	-- The same 0.3 ms within 2%
	{ figure = "tick work p50", values = { 20, 20.3, 20.3, 20 }, verdict = "NOISE" },
	-- Past 2% and inside the gap between the two old sessions, then the two new ones, then past both
	{ figure = "simulate p50", values = { 5, 6.2, 6.2, 6 }, verdict = "NOISE" },
	{ figure = "simulate p50", values = { 5, 5.2, 6.2, 5 }, verdict = "NOISE" },
	{ figure = "simulate p50", values = { 5, 6.2, 6.6, 5.5 }, verdict = "REAL worse" },
	{ figure = "served share", values = { 0.5, 0.52, 0.52, 0.5 }, verdict = "REAL better" },
	{ figure = "served share", values = { 0.5, 0.48, 0.48, 0.5 }, verdict = "REAL worse" },
	{ figure = "ticks", values = { 100, 110, 110, 100 }, verdict = "REAL more" },
	{ figure = "ticks deferred", values = { 100, 90, 90, 100 }, verdict = "REAL less" },
	{ figure = "tests", values = { 100, 105, 105, 100 }, verdict = "REAL more" },
	{ figure = "records cut", values = { 0, 1, 1, 0 }, verdict = "REAL worse" },
	-- The work moved by over a tenth, up as well as down
	{
		figure = "tests",
		values = { 100, 120, 120, 100 },
		verdict = "REAL more",
		work = "WORK CHANGED: tests +20.0%",
	},
	{
		figure = "served share",
		values = { 0.5, 0.4, 0.4, 0.5 },
		verdict = "REAL worse",
		work = "WORK CHANGED: served share -20.0%",
	},
}

-- A session read from the fixture's text
local function read(options: Run.Options): Read.Session
	return Read.text(Run(options))
end

-- A load's row of a figure, which the result has to hold
local function rowOf(result: Judge.Result, load: string, figure: string): Judge.Row
	for _, row: Judge.Row in result.rows do
		if row.load == load and row.figure == figure then
			return row
		end
	end

	error(`No row for {load} {figure}`)
end

-- The first row but the ones named that reads something else than a verdict with no moved work, nil when none does
local function other(result: Judge.Result, verdict: string, but: { string }): string?
	for _, row: Judge.Row in result.rows do
		local name: string = `{row.load} {row.figure}`
		if (row.verdict ~= verdict or row.work) and not table.find(but, name) then
			return `{name} read {row.verdict}, {row.work}`
		end
	end

	return nil
end

-- Whether two figures are the same but for a mean's rounding
local function same(value: number?, wanted: number): boolean
	return value ~= nil and math.abs(value - wanted) < LEEWAY
end

return function (): (boolean, string | nil)
	local old: Read.Session = read({})
	local up: Read.Session = read({ work = UP })

	-- 1) Four equal sessions are all noise, each row's 2% of its old value
	local equal: Judge.Result = Judge.compare({ old, old, old, old })
	local loud: string? = other(equal, "NOISE", {})
	local still: Judge.Row = rowOf(equal, "S3Npcs", "tick work p50")
	if loud or not equal.comparable then
		return false, `Four equal sessions, comparable {equal.comparable}: {loud}`
	elseif not same(still.noise, OLD_WORK * LEAST) or table.concat(equal.loops, " ") ~= "9.5 9.5 9.5 9.5" then
		return false, `Four equal sessions gave noise {still.noise} and the loops {table.concat(equal.loops, " ")}`
	end

	-- 2) 0.8 ms more in both new sessions is real, and nothing once one seed went the other way or stayed put
	local worse: Judge.Result = Judge.compare({ old, up, up, old })
	local work: Judge.Row = rowOf(worse, "S3Npcs", "tick work p50")
	local rest: string? = other(worse, "NOISE", { "S3Npcs tick work p50" })
	if work.verdict ~= "REAL worse" or work.work or rest then
		return false, `0.8 ms more tick work read {work.verdict}, {work.work}, and {rest}`
	elseif not same(work.old, OLD_WORK) or not same(work.new, NEW_WORK) or not same(work.change, CHANGE) then
		return false, `0.8 ms more tick work gave {work.old} to {work.new}, {work.change}`
	end

	for _, seeds: { number } in { REVERSED, UNMOVED } do
		local mixed: Read.Session = read({ work = seeds })
		local row: Judge.Row = rowOf(Judge.compare({ old, mixed, mixed, old }), "S3Npcs", "tick work p50")
		if row.verdict ~= "NOISE" or not same(row.change, CHANGE) then
			return false, `0.8 ms more with a third seed of {seeds[3]} ms read {row.verdict} at {row.change}`
		end
	end

	-- 3) One value a session, 20.6 against 18.0 µs with gaps of 0.2
	local steps: { Read.Session } = {}
	for _, average: number in AVERAGES do
		table.insert(steps, read({ average = average }))
	end

	local walks: Judge.Row = rowOf(Judge.compare(steps), "G1Walks", "step average")
	if walks.verdict ~= "REAL better" or not same(walks.old, 20.6) or not same(walks.new, 18) then
		return false, `A step of 20.6 against 18.0 µs read {walks.verdict}, {walks.old} to {walks.new}`
	end

	-- 4) Records 15% down keep a real change's verdict and are named beside it, on that load's every row
	local fewer: Read.Session = read({ work = UP, records = RECORDS * FEWER })
	local moved: Judge.Result = Judge.compare({ old, fewer, fewer, old })
	local kept: Judge.Row = rowOf(moved, "S3Npcs", "tick work p50")
	local records: Judge.Row = rowOf(moved, "S3Npcs", "records")
	local beside: Judge.Row = rowOf(moved, "S3Npcs", "decode p50")
	local named: string = "WORK CHANGED: records -15.0%"
	if kept.verdict ~= "REAL worse" or kept.work ~= named then
		return false, `Tick work beside fewer records read {kept.verdict}, {kept.work}`
	elseif records.verdict ~= "REAL less" or beside.verdict ~= "NOISE" or beside.work ~= named then
		return false, `Fewer records read {records.verdict} beside {beside.verdict}, {beside.work}`
	elseif rowOf(moved, "G1Walks", "step average").work then
		return false, "G1Walks was given another load's moved work"
	end

	-- 5) No verdict stands across loops of 9.5 and 13.5, nor any others over a tenth apart
	local slow: Read.Session = read({ work = UP, loop = 13.5 })
	local apart: Judge.Result = Judge.compare({ old, slow, slow, old })
	local judged: string? = other(apart, "NOT COMPARABLE", {})
	if apart.comparable or judged then
		return false, `Loops of 9.5 against 13.5 were comparable {apart.comparable}: {judged}`
	end

	for _, pace: Pace in PACES do
		local sessions: { Read.Session } = {}
		for _, loop: number in pace.loops do
			local session: Read.Session = { loops = { loop }, loads = {}, cut = {} }
			table.insert(sessions, session)
		end

		local result: Judge.Result = Judge.compare(sessions)
		local loops: string = table.concat(pace.loops, " ")
		if result.comparable ~= pace.comparable or table.concat(result.loops, " ") ~= loops then
			return false, `Loops of {loops} gave {table.concat(result.loops, " ")}, comparable {result.comparable}`
		end
	end

	-- 6) A G8 in the first two sessions alone is unjudged with its values shown, and the rest is judged
	local without: Read.Session = read({ without = "Bots G8" })
	local partial: Judge.Result = Judge.compare({ old, up, without, without })
	local lone: Judge.Row = rowOf(partial, "G8", "body lenient")
	if lone.verdict ~= "UNJUDGED" or lone.noise or lone.old ~= 104.63 or lone.new ~= 104.63 then
		return false, `A G8 in two sessions read {lone.verdict}, {lone.old} to {lone.new}, noise {lone.noise}`
	elseif rowOf(partial, "G5", "remote p95").verdict ~= "NOISE" then
		return false, "A G5 in all four sessions was not judged beside a G8 in two"
	end

	-- A load only the new build has gives an old value that is not a number, the one value that differs from itself
	local added: Judge.Row = rowOf(Judge.compare({ without, old, old, without }), "G8", "body lenient")
	if added.verdict ~= "UNJUDGED" or added.old == added.old or added.new ~= 104.63 then
		return false, `A G8 in the new sessions alone read {added.verdict}, {added.old} to {added.new}`
	end

	-- 7) A seed only some sessions have leaves its load unjudged
	local short: Read.Session = read({ work = { UP[1], UP[2] } })
	local seeds: string = rowOf(Judge.compare({ old, short, short, old }), "S3Npcs", "tick work p50").verdict
	if seeds ~= "UNJUDGED" then
		return false, `Two seeds against three read {seeds}`
	end

	-- 8) Each figure's own least noise and words, and the work it names
	for index: number, single: Single in SINGLES do
		local sessions: { Read.Session } = {}
		for _, value: number in single.values do
			local figures: Read.Figures = { [single.figure] = value }
			local session: Read.Session = { loops = { 9.5 }, loads = { S1 = { figures } }, cut = {} }
			table.insert(sessions, session)
		end

		local row: Judge.Row = rowOf(Judge.compare(sessions), "S1", single.figure)
		if row.verdict ~= single.verdict or row.work ~= single.work then
			local values: string = table.concat(single.values, " ")

			return false, `Single {index}, {single.figure} at {values}, read {row.verdict}, {row.work}`
		end
	end

	-- 9) The loads come in their own order, then by name
	local many: Read.Session = read({})
	many.loads.S9 = many.loads.G5
	many.loads.S1 = many.loads.G5

	local listed: { string } = {}
	for _, row: Judge.Row in Judge.compare({ many, many, many, many }).rows do
		if row.load ~= listed[#listed] then
			table.insert(listed, row.load)
		end
	end

	if table.concat(listed, " ") ~= table.concat(ORDER, " ") then
		return false, `The loads were listed {table.concat(listed, " ")}`
	end

	-- 10) The label by the median of every loop
	local fast: string, edge: string = Judge.label(FAST_LOOPS), Judge.label(AT_LINE)
	local past: string, late: string = Judge.label(PAST_LINE), Judge.label(SLOW_LOOPS)
	if fast ~= "FAST, loop 9.66 µs" or edge ~= "FAST, loop 10.50 µs" then
		return false, `Fast loops were labeled {fast} and {edge}`
	elseif past ~= "SLOW, loop 10.51 µs, 1.11 times 9.47" or late ~= "SLOW, loop 14.32 µs, 1.51 times 9.47" then
		return false, `Slow loops were labeled {past} and {late}`
	end

	return true, nil
end
