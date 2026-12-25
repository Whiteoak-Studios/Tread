--[[
    A plain G8 run's report, as LateReveals, HarnessesSmoke and Run all
    print it, keeps every line it kept before with the reveal timing beside
    them, and leaves out its G4 line
--]]

--!strict
local Halves = require("../../Fixtures/DevLive/Halves")
local HalvesLines = require("../../Fixtures/DevLive/HalvesLines")

local BEFORE: string = Halves.BEFORE
local LOAD: string = Halves.LOAD

local runLines: (name: string, seeds: { number }) -> { HalvesLines.Line } = HalvesLines.runLines
local firstDifference: (text: string, expected: string) -> string = HalvesLines.firstDifference

type Line = HalvesLines.Line
type Mounted = Halves.Mounted

return function (): (boolean, string | nil)
	local _: Mounted, LiveRuns: any, config: any, full: any = Halves.happy()

	-- 1) A plain G8 run's lines, as LateReveals, HarnessesSmoke and Run all print them, all kept as before with the
	-- reveal timing beside them
	local plainReport: any = LiveRuns.report(BEFORE, config.reportBytes, config.dropped)
	local plainKept: { string } = {}
	for _, each: Line in runLines(LOAD, full.seeds) do
		if each.kept[LOAD] then
			LiveRuns.collect(plainReport, each.text)
			table.insert(plainKept, each.text)
		end
	end

	local plainText: string = LiveRuns.text(plainReport)
	local plainDue: string = table.concat(plainKept, "\n")
	if plainReport.full or plainText ~= plainDue then
		return false, `{BEFORE}'s report, {plainReport.bytes} B: {firstDifference(plainText, plainDue)}`
	end

	-- 2) And a plain G8 run's G4 line left out too, which would put that report past what the server keeps
	local floors: any = LiveRuns.report(BEFORE, config.reportBytes, config.dropped)
	for _, each: Line in runLines(LOAD, full.seeds) do
		if string.find(each.text, " floors, upstream and stuck: ", 1, true) then
			LiveRuns.collect(floors, each.text)
		end
	end

	if LiveRuns.text(floors) ~= "" then
		return false, `{BEFORE}'s report kept its G4 lines:\n{LiveRuns.text(floors)}`
	end

	return true, nil
end
