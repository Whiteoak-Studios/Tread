--[[
    Reads one session's saved text, a panel report, a LogService history or
    Studio's own log, into the figures its loads printed by seed, and the
    calibration loops beside them
--]]

--!strict
local LINE: string = "[^\r\n]+" -- One line, either line ending skipped
local LOGGED: string = "%[FLog::CreatorOutput%] (.*)$" -- What follows the mark Studio's own log puts before a line
local CALIBRATION: string = " calibration.-: native loop µs a pass of %d+ B p50/p95 ([%d%.]+)/"
local SEEDED: string = "^Bots (%w+) seed (%d+):? (.+)$" -- A load marked with a distance or a mode holds more than %w
local STARTING: string = "^starting with (%d+) real players"
local GROUP: string = "^group %w+: (%d+) bots,"
local WALKS: string = "G1Walks" -- The one load whose line names no seed
local WALKS_SEED: number = 1 -- What its figures are kept under
local FLOORS: string = "floors"

-- A figure's number, then one a pattern passes over. Each pattern goes on past its number, so none is read cut in half
local N: string = "([%d%.]+)"
local S: string = "[%d%.]+"

export type Figures = { [string]: number } -- By the names in LINES
export type Session = {
	loops: { number }, -- Each calibration line's native loop p50, µs, in the order printed
	loads: { [string]: { [number]: Figures } }, -- By load, then seed
	cut: { string }, -- Each figure whose line was cut short, as "S3Npcs seed 1 simulate p50"
}

-- One of the lines a seed prints
type Line = {
	name: string, -- What an error calls it
	head: string, -- What it starts with, after any `Bots <load> seed <n>`
	only: string?, -- The one load that has to have it, nil for every load
	except: string?, -- A load that may leave it out
	figures: { { string } }, -- Each figure's name, then its pattern
}

-- What the text gave of one seed since it last started
type Seed = { load: string, seed: number, players: number, lines: { [string]: string } }

local LINES: { Line } = {
	{ name = "starting", head = "starting with ", figures = {} },
	{
		name = "tick stages",
		head = "Tread tick stages a tick,",
		figures = {
			{ "tick work p50", `ms p50/p95/p99 {N}/` },
			{ "ticks", `ms p50/p95/p99 {S}/{S}/{S}; (%d+) ticks` },
		},
	},
	{
		name = "Heartbeat",
		head = "Tread ms a Heartbeat over every Heartbeat,",
		figures = {
			{ "Heartbeat p95", `p50/p95/p99 {S}/{N}/` },
			{ "ticks deferred", "over %d+ Heartbeats; (%d+) ticks deferred" },
		},
	},
	{
		name = "counts",
		head = "counts,",
		figures = {
			{ "records", `recordsSent a relay run {N}/` },
			{ "tests", `antiEspTests a tick {N}/` },
		},
	},
	{
		name = FLOORS,
		head = "floors, upstream and stuck:",
		except = "G8",
		figures = {
			{ "records cut", "(%d+) records cut over the window" },
			{ "left", "(%d+) viewer turns the relay left" },
			{ "relay skipped", "(%d+) relay ticks skipped" },
			{ "far halvings", "(%d+) far halvings" },
			{ "rounds dropped", "(%d+) rounds dropped" },
		},
	},
	{
		name = "summary",
		head = "summary over ",
		figures = {
			{ "decode p50", `[:;] decodeMs {N}/` },
			{ "simulate p50", `[:;] simulateMs {N}/` },
			{ "npcs p50", `[:;] npcsMs {N}/` },
			{ "history p50", `[:;] historyMs {N}/` },
			{ "relay p50", `[:;] relayMs {N}/` },
			{ "NPCs waited", `[:;] npcsWaited {N}/` },
			{ "fail-opens", `[:;] antiEspFailOpens {N}/` },
			{ "owner mismatches", `[:;] ownerMismatches {S}/{S}/{N};` },
			{ "viewer bytes p95", `[:;] viewerBytes {S}/{N}/` },
		},
	},
	{
		name = "ClientCost",
		head = "probe: ClientCost",
		only = "G5",
		figures = {
			{ "remote p50", `remote ms p50/p95/p99 {N}/` },
			{ "remote p95", `remote ms p50/p95/p99 {S}/{N}/` },
			{ "pose p50", ` pose {N}/` },
			{ "draw p50", `, draw {N}/` },
			{ "layer p50", `, layer {N}/` },
		},
	},
	{
		name = "late reveals",
		head = "probe: G8:",
		only = "G8",
		figures = {
			{ "body lenient", `; body lenient %d+ %({N} a viewer` },
			{ "body strict", `; body lenient %d+ %({S} a viewer%-hour%), strict %d+ %({N} a viewer` },
			{ "hull lenient", `; hull lenient %d+ %({N} a viewer` },
			{ "hull strict", `; hull lenient %d+ %({S} a viewer%-hour%), strict %d+ %({N} a viewer` },
			{ "hull only lenient", `; hull only lenient %d+ %({N} a viewer` },
			{ "hull only strict", `; hull only lenient %d+ %({S} a viewer%-hour%), strict %d+ %({N} a viewer` },
		},
	},
}

local STEPS: Line = {
	name = "steps on terrain",
	head = "G1Walks steps on terrain:",
	figures = {
		{ "step average", `average {N} µs` },
		{ "step p99", `p50/p95/p99/max {S}/{S}/{N}/` },
	},
}

local Read = {
	SHARE = "served share", -- The one figure worked out from others
	FIGURES = {} :: { string }, -- Every figure in the order a table lists them, filled below
}

-- The seeded lines' own come first, then the share, then G1Walks' two
for _, line: Line in LINES do
	for _, figure: { string } in line.figures do
		table.insert(Read.FIGURES, figure[1])
	end
end

table.insert(Read.FIGURES, Read.SHARE)

for _, figure: { string } in STEPS.figures do
	table.insert(Read.FIGURES, figure[1])
end

-- The record of a load's seed, put at the end of the list at its first line
local function recordOf(seeds: { Seed }, load: string, seed: number): Seed
	for _, record: Seed in seeds do
		if record.load == load and record.seed == seed then
			return record
		end
	end

	local record: Seed = { load = load, seed = seed, players = 0, lines = {} }
	table.insert(seeds, record)

	return record
end

--[[
    Keeps a seed's line under its name. A start clears what the seed had, so
    a load run twice keeps its last run, and a line with none of the heads,
    such as each read's `second <n>: `, is passed over
--]]

local function keep(record: Seed, rest: string)
	local real: string? = string.match(rest, STARTING)
	if real then
		record.players = tonumber(real) :: number
		record.lines = {}
	end

	local bots: string? = string.match(rest, GROUP)
	if bots then
		record.players += tonumber(bots) :: number
	end

	for _, line: Line in LINES do
		if string.sub(rest, 1, #line.head) == line.head then
			record.lines[line.name] = rest
		end
	end
end

--[[
    The figures of one seed's lines, stopping at a line it has to have and
    lacks. A figure its line was cut before is left out and named in cut
--]]

local function figuresOf(record: Seed, cut: { string }): Figures
	local load: string = record.load
	local label: string = `{load} seed {record.seed}`
	local figures: Figures = {}

	for _, line: Line in load == WALKS and { STEPS } or LINES do
		local rest: string? = record.lines[line.name]
		if not rest then
			if line.except ~= load and (line.only == nil or line.only == load) then
				error(`{label} has no {line.name} line`, 0)
			end

			continue
		end

		for _, figure: { string } in line.figures do
			local value: number? = tonumber(string.match(rest, figure[2]) or "")
			if value then
				figures[figure[1]] = value
			else
				table.insert(cut, `{label} {figure[1]}`)
			end
		end
	end

	if record.lines[FLOORS] then
		local left: number?, skipped: number?, ticks: number? = figures.left, figures["relay skipped"], figures.ticks
		local turns: number = record.players * ((ticks or 0) - (skipped or 0))

		if left and skipped and turns > 0 then
			figures[Read.SHARE] = 1 - left / turns
		else
			table.insert(cut, `{label} {Read.SHARE}`)
		end
	end

	return figures
end

--[[
    One session's text as its loops and its figures. A text with no load or
    no calibration line raises an error, as a seed that lacks a line does,
    each as one line that says what is missing
--]]

function Read.text(text: string): Session
	local session: Session = { loops = {}, loads = {}, cut = {} }
	local seeds: { Seed } = {}

	for whole: string in string.gmatch(text, LINE) do
		local line: string = string.match(whole, LOGGED) or whole

		local loop: number? = tonumber(string.match(line, CALIBRATION) or "")
		if loop then
			table.insert(session.loops, loop)
		end

		if string.sub(line, 1, #STEPS.head) == STEPS.head then
			recordOf(seeds, WALKS, WALKS_SEED).lines[STEPS.name] = line
		end

		local load: string?, seed: string?, rest: string? = string.match(line, SEEDED)
		if load and seed and rest then
			keep(recordOf(seeds, load, tonumber(seed) :: number), rest)
		end
	end

	if #seeds == 0 then
		error("The text has no load's lines", 0)
	elseif #session.loops == 0 then
		error("The text has no calibration line", 0)
	end

	for _, record: Seed in seeds do
		local bySeed: { [number]: Figures } = session.loads[record.load] or {}
		session.loads[record.load] = bySeed
		bySeed[record.seed] = figuresOf(record, session.cut)
	end

	return session
end

return Read
