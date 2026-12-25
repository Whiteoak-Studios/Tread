--[[
    LateRevealsHalves' whole report, the booted half's lines where it ran
    them: under the report's size, every line the half keeps there in
    order and none it drops, then the verdict
--]]

--!strict
local Halves = require("../../Fixtures/DevLive/Halves")
local HalvesLines = require("../../Fixtures/DevLive/HalvesLines")

local NAME: string = Halves.NAME
local HALF_EVENT: string = "^half (%S+)$" -- What the stand-in run adds to the events as a half is asked for
local VERDICT: string = `Runner PASS {NAME}: passed`

local runLines: (name: string, seeds: { number }) -> { HalvesLines.Line } = HalvesLines.runLines
local firstDifference: (text: string, expected: string) -> string = HalvesLines.firstDifference

type Line = HalvesLines.Line
type Mounted = Halves.Mounted

return function (): (boolean, string | nil)
	local happy: Mounted, LiveRuns: any, config: any, full: any = Halves.happy()

	-- The booted half's run, whose printed lines and halves asked for the report is made of
	happy.scenario()

	-- The whole report, the half's lines where it ran them: under the size, every line the half keeps there in
	-- order and none it drops, then the verdict
	local report: any = LiveRuns.report(NAME, config.reportBytes, config.dropped)
	local kept: { string } = {}

	for _, event: string in happy.events do
		local half: string? = string.match(event, HALF_EVENT)
		if half then
			for _, each: Line in runLines(half, full.seeds) do
				LiveRuns.collect(report, each.text)
				if each.kept[half] then
					table.insert(kept, each.text)
				end
			end
		else
			LiveRuns.collect(report, event)
			table.insert(kept, event)
		end
	end

	LiveRuns.collect(report, VERDICT)
	table.insert(kept, VERDICT)

	local whole: string = LiveRuns.text(report)
	local due: string = table.concat(kept, "\n")
	local bytes: number = #due + 1 -- What the head would hold: each kept line with its newline, the last's included
	if report.full then
		return false, `{NAME}'s report came to {bytes} B, past its {config.reportBytes} B, and was cut`
	elseif whole ~= due then
		return false, `{NAME}'s report, {report.bytes} B: {firstDifference(whole, due)}`
	end

	return true, nil
end
