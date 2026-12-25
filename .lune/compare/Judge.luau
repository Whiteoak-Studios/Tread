--[[
    Judges a new build against an old one from four sessions of one sitting,
    each change against the noise those sessions show, and says how fast the
    PC ran
--]]

--!strict
local Read = require("./Read")

local OLD: { number } = { 1, 4 } -- The sessions come in the order old, new, new, old
local NEW: { number } = { 2, 3 }
local FLOOR: number = 0.02 -- The least noise, as a share of the old value
local SPIKY: { [string]: number } = { ["Heartbeat p95"] = 0.2, ["remote p95"] = 0.2 } -- Their least noise, ms, instead
local SHARE: string = Read.SHARE -- The one figure where higher is better
local COUNTS: { [string]: boolean } = { ticks = true, ["ticks deferred"] = true, records = true, tests = true }
local WORK: { string } = { "records", "tests", SHARE } -- What a load's work is known by
local MOVED: number = 0.1 -- The share the work or the loop may move by before the rows say so
local PERCENT: number = 100
local FAST_LOOP: number = 10.5 -- µs, the slowest median loop of a PC at its full speed
local FIRST_LOOP: number = 9.47 -- µs, the full-speed loop a slow one is set against
local HUNDREDTHS: number = 100
local LOADS: { string } = { "S3Npcs", "S4Npcs", "G5", "G8", "G1Walks" } -- The first loads of a table, the rest by name

export type Row = {
	load: string,
	figure: string,
	old: number, -- The mean of the two old sessions' medians over the seeds, not a number when neither has one
	new: number,
	change: number, -- New less old
	noise: number?, -- nil for a figure some session lacks
	verdict: string,
	work: string?, -- "WORK CHANGED: records -15.2%"
}
export type Result = { comparable: boolean, loops: { number }, rows: { Row } } -- loops: each session's median

type BySeed = { [number]: number } -- One figure's value in each seed of a session

local Judge = {}

-- The middle of a list's or a session's values, the mean of the middle two for an even count. It needs one at least
local function median(values: { [number]: number }): number
	local sorted: { number } = {}
	for _, value: number in values do
		table.insert(sorted, value)
	end

	table.sort(sorted)

	return (sorted[math.ceil(#sorted / 2)] + sorted[#sorted // 2 + 1]) / 2
end

-- The mean over a side's sessions of those that have a value, not a number when none does
local function mean(values: { [number]: number }, side: { number }): number
	local sum: number, count: number = 0, 0
	for _, session: number in side do
		local value: number? = values[session]
		if value then
			sum += value
			count += 1
		end
	end

	return sum / count
end

--[[
    Whether every seed's own change goes the way the whole change does. One
    value a session needs no more than that: a change larger than both
    sides' gaps already puts both new sessions on one side of both old ones
--]]

local function agrees(sessions: { BySeed }, seeds: { number }, change: number): boolean
	local old1: BySeed, old2: BySeed = sessions[OLD[1]], sessions[OLD[2]]
	local new1: BySeed, new2: BySeed = sessions[NEW[1]], sessions[NEW[2]]

	for _, seed: number in seeds do
		if (new1[seed] + new2[seed] - old1[seed] - old2[seed]) * change <= 0 then
			return false
		end
	end

	return true
end

-- What a change past the noise in every seed is called
local function real(figure: string, change: number): string
	if COUNTS[figure] then
		return change > 0 and "REAL more" or "REAL less"
	end

	return (change > 0) == (figure == SHARE) and "REAL better" or "REAL worse"
end

--[[
    One figure of a load judged over the four sessions, nil when none of
    them has it, and unjudged when some session lacks it in some seed
--]]

local function judge(sessions: { Read.Session }, load: string, figure: string): Row?
	local values: { BySeed } = {}
	local medians: { [number]: number } = {}
	local held: { [number]: number } = {} -- How many sessions have the figure in each seed
	local seeds: { number } = {}
	local whole: boolean = true

	for index: number, session: Read.Session in sessions do
		values[index] = {}

		for seed: number, figures: Read.Figures in session.loads[load] or {} do
			local value: number? = figures[figure]
			if value then
				values[index][seed] = value
				held[seed] = (held[seed] or 0) + 1
			end
		end

		if next(values[index]) then
			medians[index] = median(values[index])
		end
	end

	for seed: number, count: number in held do
		table.insert(seeds, seed)
		whole = whole and count == #sessions
	end

	if #seeds == 0 then
		return nil
	end

	local old: number, new: number = mean(medians, OLD), mean(medians, NEW)
	local row: Row = {
		load = load,
		figure = figure,
		old = old,
		new = new,
		change = new - old,
		noise = nil,
		verdict = "UNJUDGED",
		work = nil,
	}

	if whole then
		local oldGap: number = math.abs(medians[OLD[1]] - medians[OLD[2]])
		local newGap: number = math.abs(medians[NEW[1]] - medians[NEW[2]])
		local noise: number = math.max(oldGap, newGap, SPIKY[figure] or old * FLOOR)
		local moved: boolean = math.abs(row.change) > noise and agrees(values, seeds, row.change)

		row.noise = noise
		row.verdict = moved and real(figure, row.change) or "NOISE"
	end

	return row
end

-- The counts of a load's work that moved past their share, each by how much, nil when none did
local function workOf(rows: { [string]: Row }): string?
	local moved: { string } = {}
	for _, figure: string in WORK do
		local row: Row? = rows[figure]
		if row and math.abs(row.change / row.old) > MOVED then
			table.insert(moved, string.format("%s %+.1f%%", figure, row.change / row.old * PERCENT))
		end
	end

	return #moved > 0 and `WORK CHANGED: {table.concat(moved, ", ")}` or nil
end

-- Every load some session has, in the order a table lists them
local function loadsOf(sessions: { Read.Session }): { string }
	local names: { string } = {}
	for _, session: Read.Session in sessions do
		for load: string in session.loads do
			if not table.find(names, load) then
				table.insert(names, load)
			end
		end
	end

	table.sort(names, function (left: string, right: string): boolean
		local leftPlace: number = table.find(LOADS, left) or math.huge
		local rightPlace: number = table.find(LOADS, right) or math.huge
		if leftPlace == rightPlace then
			return left < right
		end

		return leftPlace < rightPlace
	end)

	return names
end

-- Two sessions' loop readings as one median
local function loopOf(sessions: { Read.Session }, side: { number }): number
	local loops: { number } = {}
	for _, session: number in side do
		table.move(sessions[session].loops, 1, #sessions[session].loops, #loops + 1, loops)
	end

	return median(loops)
end

--[[
    Every figure of every load judged over four sessions, given in the order
    old, new, new, old. No verdict stands when the PC's own speed moved
    between the two sides, which the loops show
--]]

function Judge.compare(sessions: { Read.Session }): Result
	local result: Result = { comparable = true, loops = {}, rows = {} }
	for _, session: Read.Session in sessions do
		table.insert(result.loops, median(session.loops))
	end

	result.comparable = math.abs(loopOf(sessions, NEW) / loopOf(sessions, OLD) - 1) <= MOVED

	for _, load: string in loadsOf(sessions) do
		local rows: { [string]: Row } = {}
		for _, figure: string in Read.FIGURES do
			local row: Row? = judge(sessions, load, figure)
			if row then
				row.verdict = result.comparable and row.verdict or "NOT COMPARABLE"
				rows[figure] = row
				table.insert(result.rows, row)
			end
		end

		-- Every row of the load carries it, so it waits until each count has been judged
		local work: string? = workOf(rows)
		for _, row: Row in rows do
			row.work = work
		end
	end

	return result
end

-- How fast the PC ran, by the median of every loop reading given
function Judge.label(loops: { number }): string
	local loop: number = median(loops)
	local shown: string = string.format("loop %.2f µs", math.round(loop * HUNDREDTHS) / HUNDREDTHS)
	if loop <= FAST_LOOP then
		return `FAST, {shown}`
	end

	return `SLOW, {shown}, {string.format("%.2f", loop / FIRST_LOOP)} times {FIRST_LOOP}`
end

return Judge
