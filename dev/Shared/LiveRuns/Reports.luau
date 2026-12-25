--[[
    A live run's report: its Output collected as it arrives up to its
    limit, closed once the run ends, its text, and that text cut into
    pieces for the dev scope
--]]

--!strict
local Types = require(script.Parent.Types)

local NEWLINE: string = "\n" -- Between the report's lines
local NEWLINE_BYTES: number = 1 -- What each line's newline adds to the report's head
local CHARACTER_BYTES: number = 4 -- The most bytes one UTF-8 character takes
local CONTINUATION_LOW: number = 0x80 -- A UTF-8 character's bytes after its first lie from here
local CONTINUATION_HIGH: number = 0xBF -- To here

type Report = Types.Report

local Reports = {}

--[[
    The report of the run of that name before any Output, which keeps at
    most limit bytes of lines and leaves out every line one of the dropped
    patterns matches
--]]

function Reports.report(name: string, limit: number, dropped: { string }): Report
	return {
		name = name,
		limit = limit,
		dropped = dropped,
		head = {},
		bytes = 0,
		full = false,
		cut = 0,
		cutBytes = 0,
		newest = nil,

		-- As dev/Server/Runner.luau prints its verdict, whose report always begins with the run's name
		verdicts = { `Runner PASS {name}:`, `Runner FAIL {name}:` },
		heard = false,
	}
end

--[[
    Takes one line of Output as it arrives: marked heard when it is the
    Runner's verdict line for the run, left out when a dropped pattern
    matches it, kept in the head while the head has room, and past that
    counted as cut, but for the newest, which the text ends with
--]]

function Reports.collect(report: Report, line: string)
	if not report.heard then
		for _, verdict: string in report.verdicts do
			if string.sub(line, 1, #verdict) == verdict then
				report.heard = true
			end
		end
	end

	for _, pattern: string in report.dropped do
		if string.find(line, pattern) then
			return
		end
	end

	local size: number = #line + NEWLINE_BYTES
	if not report.full and report.bytes + size <= report.limit then
		table.insert(report.head, line)
		report.bytes += size
		return
	end

	report.full = true

	local newest: string? = report.newest
	if newest then
		report.cut += 1
		report.cutBytes += #newest
	end

	report.newest = line
end

--[[
    Ends the report of a run whose verdict line never arrived with a line
    saying so, after the seconds the server waited for it, and leaves one
    that has its verdict line as it is
--]]

function Reports.close(report: Report, seconds: number)
	if not report.heard then
		Reports.collect(report, `No verdict line from the Runner for {report.name} arrived within {seconds} s`)
	end
end

--[[
    The report's text: the head, then, once the head is full, how many
    lines and bytes were cut and the newest line, a line each
--]]

function Reports.text(report: Report): string
	local lines: { string } = table.clone(report.head)
	if report.cut > 0 then
		table.insert(lines, `... {report.cut} lines ({report.cutBytes} B) cut`)
	end

	local newest: string? = report.newest
	if newest then
		table.insert(lines, newest)
	end

	return table.concat(lines, NEWLINE)
end

--[[
    Cuts a text into pieces of at most size bytes that join back byte for
    byte, none for an empty text. A cut that would split a UTF-8 character
    backs off to its first byte. It errors on a size that is no whole
    number of at least one character's most bytes
--]]

function Reports.split(text: string, size: number): { string }
	if not (size >= CHARACTER_BYTES) or size % 1 ~= 0 then
		error(`LiveRuns.split cuts pieces of a whole number of bytes from {CHARACTER_BYTES}, not {size}`, 2)
	end

	local pieces: { string } = {}
	local from: number = 1

	-- Each piece holds at least size less a character's bytes, so every pass moves on
	while from <= #text do
		local to: number = math.min(from + size - 1, #text)

		-- A character's bytes after its first are at most three, so a stray run of them in malformed text is cut where
		-- the backing off stops
		for _ = 1, CHARACTER_BYTES - 1 do
			local following: number? = string.byte(text, to + 1)
			if following == nil or following < CONTINUATION_LOW or following > CONTINUATION_HIGH then
				break
			end

			to -= 1
		end

		table.insert(pieces, string.sub(text, from, to))
		from = to + 1
	end

	return pieces
end

return Reports
