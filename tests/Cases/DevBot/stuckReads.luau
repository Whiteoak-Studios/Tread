--[[
    The window's stuck reports, every body's from each read of the stats:
    their sum, the first and last read holding any, counted from 1, and how
    many did, on G4's line, and a window with none prints 0 and no seconds
--]]

--!strict
local Window = require("../../Fixtures/DevStep/Window")

local LABEL: string = "Bots G5 seed 1"
local EVERY_BODY: string = "stuck reports of every body, real players and NPCs too"
local WHOSE: string = `{EVERY_BODY}, where a group line counts its bots' alone`

-- Each read's stuck reports, which sum to 100 in the reads 2, 3 and 5
local READS: { number } = { 0, 40, 40, 0, 20 }

--[[
    The window's stuck reports after reads of the stats' reports as given
--]]

local function stuckOf(Run: any, reads: { any }): any
	local stuck: any = { total = 0, reads = 0, first = 0, last = 0, seconds = 0 }
	for _, reports: any in reads do
		Run.stuck(stuck, reports)
	end

	return stuck
end

--[[
    G4's line's last part, its stuck reports, for a window's
--]]

local function partOf(Run: any, stuck: any): string
	local taken: any = Window.taken()
	taken.stuck = stuck

	local parts: { string } = string.split(Run.g4Line(LABEL, taken), "; ")

	return parts[#parts]
end

return function (): (boolean, string | nil)
	local Run: any = Window.run()

	-- 1) The reads 0, 40, 40, 0 and 20: 100 over the window in 3 seconds, the first 2 and the last 5, with the
	-- other kinds a read carries left out
	local reads: { any } = {}
	for _, count: number in READS do
		table.insert(reads, { stuck = count, standIn = 7 })
	end

	local stuck: any = stuckOf(Run, reads)
	local held: string = `{stuck.total} over {stuck.reads} reads, {stuck.seconds} holding any from {stuck.first}`
	if stuck.total ~= 100 or stuck.reads ~= 5 or stuck.seconds ~= 3 or stuck.first ~= 2 or stuck.last ~= 5 then
		return false, `The reads 0, 40, 40, 0 and 20 gave {held} to {stuck.last}`
	end

	local part: string = partOf(Run, stuck)
	local due: string = `{WHOSE}: 100 over the window in 3 seconds, the first second 2 and the last 5`
	if part ~= due then
		return false, `The line's stuck part read:\n{part}\nnot:\n{due}`
	end

	-- 2) A window whose reads held none, a read naming the kind at 0, one naming other kinds and one with no
	-- reports: 0 and no seconds
	local none: any = stuckOf(Run, { { stuck = 0 }, { standIn = 3 }, {} })
	Run.stuck(none, nil)

	local quiet: string = partOf(Run, none)
	if none.reads ~= 4 or quiet ~= `{WHOSE}: 0 over the window` then
		return false, `A window of {none.reads} reads with no stuck reports printed:\n{quiet}`
	end

	return true, nil
end
