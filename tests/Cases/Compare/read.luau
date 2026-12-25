--[[
    A session's text gives each figure the harness printed, with or without
    the log's prefix, names those a cut line lost, never reads a number cut
    in half, and is refused when a line a seed has to have is missing
--]]

--!strict
local Read = require("../../../.lune/compare/Read")
local Run = require("../../Fixtures/Compare/Run")

local LOOP: number = 9.5
local LOOPS: number = 5 -- Two of G1Walks and one of each load
local WORK: { number } = { 13.665, 13.936, 13.648 } -- S3Npcs' tick work p50 by seed
local LATER_WORK: { number } = { 14.1, 14.2, 14.3 }
local AVERAGE: number = 20.58 -- G1Walks' step, µs
local LATER_AVERAGE: number = 21.7
local LOG_BYTES: number = 951 -- Where Studio's own log cuts a line
local SHORTEST: number = 100 -- Bytes that keep every line's head, and every start, group and calibration whole
local LONGEST: number = 1700 -- Bytes past the longest line's end

-- Each seeded load's figures as the text prints them, their tick work and the share apart
local SEEDED: Read.Figures = {
	ticks = 2415,
	["Heartbeat p95"] = 13.612,
	["ticks deferred"] = 1208,
	records = 1427.1,
	tests = 331.95,
	["decode p50"] = 1.328,
	["simulate p50"] = 4.781,
	["npcs p50"] = 0.049,
	["history p50"] = 0.346,
	["relay p50"] = 4.325,
	["NPCs waited"] = 79,
	["fail-opens"] = 53,
	["owner mismatches"] = 9.375,
	["viewer bytes p95"] = 3052,
}

-- And their floors line's, the share over 239 players, 1 real and bots of 149 and 89, on the 2,410 ticks relayed
local FLOORS: Read.Figures = {
	["records cut"] = 3,
	left = 37000,
	["relay skipped"] = 5,
	["far halvings"] = 1000,
	["rounds dropped"] = 2,
	["served share"] = 1 - 37000 / (239 * (2415 - 5)),
}

local CLIENT_COST: Read.Figures = {
	["remote p50"] = 2.504,
	["remote p95"] = 2.987,
	["pose p50"] = 0.301,
	["draw p50"] = 1.312,
	["layer p50"] = 0.668,
}

local LATE_REVEALS: Read.Figures = {
	["body lenient"] = 104.63,
	["body strict"] = 286.56,
	["hull lenient"] = 917,
	["hull strict"] = 1060.28,
	["hull only lenient"] = 878.35,
	["hull only strict"] = 978.98,
}

-- What each text left without the lines that hold some words is refused with
local REFUSED: { { string } } = {
	{ "Bots S3Npcs seed 1: starting", "S3Npcs seed 1 has no starting line" },
	{ "Bots S3Npcs seed 2 Tread tick stages", "S3Npcs seed 2 has no tick stages line" },
	{ "Bots S3Npcs seed 3 Tread ms a Heartbeat over every", "S3Npcs seed 3 has no Heartbeat line" },
	{ "Bots S3Npcs seed 2 counts", "S3Npcs seed 2 has no counts line" },
	{ "Bots G5 seed 1 floors", "G5 seed 1 has no floors line" },
	{ "Bots G8 seed 1 summary", "G8 seed 1 has no summary line" },
	{ "Bots G5 seed 1 probe", "G5 seed 1 has no ClientCost line" },
	{ "Bots G8 seed 1 probe", "G8 seed 1 has no late reveals line" },
	{ " calibration", "The text has no calibration line" },
	{ "", "The text has no load's lines" },
}

-- What a seed's figures should be, its tick work with some tables of them joined
local function joined(work: number, parts: { Read.Figures }): Read.Figures
	local all: Read.Figures = { ["tick work p50"] = work }
	for _, part: Read.Figures in parts do
		for name: string, value: number in part do
			all[name] = value
		end
	end

	return all
end

-- Every load's figures of the fixture's text by seed, S3Npcs' tick work and G1Walks' step as given
local function expected(work: { number }, average: number): { [string]: { [number]: Read.Figures } }
	return {
		S3Npcs = {
			joined(work[1], { SEEDED, FLOORS }),
			joined(work[2], { SEEDED, FLOORS }),
			joined(work[3], { SEEDED, FLOORS }),
		},
		G5 = { joined(WORK[1], { SEEDED, FLOORS, CLIENT_COST }) },
		G8 = { joined(WORK[1], { SEEDED, LATE_REVEALS }) },
		G1Walks = { { ["step average"] = average, ["step p99"] = 97 } },
	}
end

--[[
    What one side has that the other lacks or gives another value, nil when
    nothing. Asked both ways, it finds a figure that should not be there too
--]]

local function lacking(from: { [string]: any }, to: { [string]: any }): string?
	for load: string, seeds: { [number]: Read.Figures } in from do
		for seed: number, figures: Read.Figures in seeds do
			for name: string, value: number in figures do
				local other: number? = to[load] and to[load][seed] and to[load][seed][name]
				if other ~= value then
					return `{load} seed {seed} {name}: {value} against {other}`
				end
			end
		end
	end

	return nil
end

-- Whether a session's loads are the ones expected, figure for figure
local function matches(name: string, session: Read.Session, loads: { [string]: any }): (boolean, string | nil)
	local missing: string? = lacking(loads, session.loads)
	if missing then
		return false, `{name} should read {missing}`
	end

	local extra: string? = lacking(session.loads, loads)
	if extra then
		return false, `{name} read {extra} expected`
	end

	return true, nil
end

return function (): (boolean, string | nil)
	-- 1) Every figure, from the plain text and from the log's, with a loop from each calibration
	local plain: string = Run({})
	local texts: { [string]: string } = { ["The plain text"] = plain, ["The log's text"] = Run({ logged = true }) }
	for name: string, text: string in texts do
		local session: Read.Session = Read.text(text)
		local matched: boolean, reason: string? = matches(name, session, expected(WORK, AVERAGE))
		if not matched then
			return false, reason
		end

		local loops: { number } = table.create(LOOPS, LOOP)
		if table.concat(session.loops, " ") ~= table.concat(loops, " ") or #session.cut > 0 then
			return false, `{name} gave the loops {table.concat(session.loops, " ")} and {#session.cut} figures cut`
		end
	end

	-- 2) A text without one of its lines is refused by the load, the seed and the line
	for _, pair: { string } in REFUSED do
		local read: boolean, result: any = pcall(Read.text, Run({ without = pair[1] }))
		if read or result ~= pair[2] then
			return false, `Without "{pair[1]}" the text gave {result}, not "{pair[2]}"`
		end
	end

	-- 3) A line the log cut keeps the figures before the cut and names those after it
	local logged: Read.Session = Read.text(Run({ logged = true, bytes = LOG_BYTES }))
	local figures: Read.Figures = logged.loads.S3Npcs[1]
	if figures["tick work p50"] ~= WORK[1] or figures["decode p50"] ~= SEEDED["decode p50"] then
		return false, `Cut at {LOG_BYTES} B, seed 1 read {figures["tick work p50"]} and {figures["decode p50"]}`
	elseif figures["simulate p50"] or not table.find(logged.cut, "S3Npcs seed 1 simulate p50") then
		return false, `Cut at {LOG_BYTES} B, the figures cut were {table.concat(logged.cut, ", ")}`
	end

	-- 4) Wherever the lines are cut, a figure still read has its whole value, and one left out is named
	local whole: Read.Session = Read.text(plain)
	local lines: { string } = string.split(plain, "\n")
	for bytes: number = SHORTEST, LONGEST do
		local kept: { string } = {}
		for _, line: string in lines do
			table.insert(kept, string.sub(line, 1, bytes))
		end

		local session: Read.Session = Read.text(table.concat(kept, "\n"))
		local changed: string? = lacking(session.loads, whole.loads)
		if changed then
			return false, `Cut at {bytes} B, the text read {changed} whole`
		end

		for load: string, seeds: { [number]: Read.Figures } in whole.loads do
			for seed: number, all: Read.Figures in seeds do
				for name: string in all do
					local named: number? = table.find(session.cut, `{load} seed {seed} {name}`)
					if (session.loads[load][seed][name] == nil) ~= (named ~= nil) then
						return false, `Cut at {bytes} B, {load} seed {seed} {name} was both read and cut, or neither`
					end
				end
			end
		end
	end

	-- 5) A load started twice keeps its second run alone, and a line only its first run had is missing
	local later: string = Run({ work = LATER_WORK, average = LATER_AVERAGE })
	local twice: Read.Session = Read.text(`{plain}\n{later}`)
	local kept: boolean, reason: string? = matches("The second run", twice, expected(LATER_WORK, LATER_AVERAGE))
	if not kept then
		return false, reason
	end

	local second: string = Run({ without = "Bots S3Npcs seed 2 counts" })
	local read: boolean, result: any = pcall(Read.text, `{plain}\n{second}`)
	if read or result ~= "S3Npcs seed 2 has no counts line" then
		return false, `A second run without a line its first run had gave {result}`
	end

	-- 6) A load marked with a distance is no load of its own, and no second run of the one it is named after
	local marked: string = string.gsub(Run({ work = LATER_WORK }), "Bots S3Npcs", "Bots S3Npcs@750")

	return matches("The text with a marked load", Read.text(`{plain}\n{marked}`), expected(WORK, AVERAGE))
end
