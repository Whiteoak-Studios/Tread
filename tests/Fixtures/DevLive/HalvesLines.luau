--[[
    Every line a G8 run prints at its most, whether a late reveals half's
    report and a plain G8 run's keep each, and the first line two reports
    differ at
--]]

--!strict
local Halves = require("./Halves")

local LOAD: string = Halves.LOAD
local BOOTED: string = Halves.BOOTED
local FROM: string = "4096.50" -- Studs the half's real player stood from the load's point, and walked, as its line prints
local WALKED: string = "10800.00"

-- The bytes of each line the halves printed a seed in Studio, less what each half's name adds to G8, the larger of
-- two halves' where they differ and by seed where seeds do, and a live plain G8 run's for the lines no half keeps
local SIZES: Sizes = {
	calibration = 178,
	start = 149,
	mode = 138, -- The Studio line's 109 and "; split off, relay clocks off", the longest its split and clocks print
	server = { 283, 282, 284 },
	heartbeat = { 444, 444, 443 },
	pooled = 175, -- At its most: three-digit ms, 36,000 Heartbeats, 12,000 deferred and 6,000 fallbacks
	tick = 303,
	counts = 240,
	floors = 558, -- G4's line at its most, worked from its format: 7-digit cuts, all 150 viewers left 2,400 times
	clocks = { 995, 996, 996 },
	city = 235,
	map = 236,
	byPoint = { 747, 754, 750 },
	probe = { 901, 901, 899 }, -- The Studio lines and "; sent set 5400 of 5400 apart", 9 viewers' 600 checks each
	summary = 3095, -- The live 3,008 and the 87 B of upstreamBytes and botUpstreamBytes at four-digit rates
	byDistance = 1000, -- The line by distance, at the most the probe may print it
	timing = 1400, -- The reveal timing line at its most with the always-sent samples
}

-- Each line's bytes, by seed where seeds differ
type Sizes = {
	calibration: number,
	start: number,
	mode: number,
	server: { number },
	heartbeat: { number },
	pooled: number,
	tick: number,
	counts: number,
	floors: number,
	clocks: { number },
	city: number,
	map: number,
	byPoint: { number },
	probe: { number },
	summary: number,
	byDistance: number,
	timing: number,
}

-- One line a run prints and whether the half's report and a plain G8 run's keep it, by the run's name
export type Line = { text: string, kept: { [string]: boolean } }

local HalvesLines = {}

--[[
    A line of a run at a size, its head filled out with x
--]]

local function fill(head: string, size: number): string
	return `{head}{string.rep("x", size - #head)}`
end

--[[
    A line and whether the half's report and a plain G8 run's keep it
--]]

local function line(text: string, booted: boolean, plain: boolean): Line
	return { text = text, kept = { [BOOTED] = booted, [LOAD] = plain } }
end

--[[
    Every line a G8 run of that name prints, its calibration then each
    seed's in the order they arrive, at the half's sizes grown by what the
    name adds to G8, with the line by distance and the reveal timing at
    their most. A plain run prints no real player's line, and its
    per-second and per-episode lines and its G4 line are left out of every
    report
--]]

function HalvesLines.runLines(name: string, seeds: { number }): { Line }
	local grow: number = #name - #LOAD
	local lines: { Line } = { line(fill(`Bots {name} calibration: `, SIZES.calibration + grow), true, true) }

	for _, seed: number in seeds do
		local label: string = `Bots {name} seed {seed}`
		local walked: string = `{FROM} studs from the load's point as the window opened, {WALKED} walked in it`
		local probe: string = `{label} probe: {name}: `

		local seedLines: { Line } = {
			line(fill(`{label}: starting with 1 real players in, `, SIZES.start + grow), true, true),
			line(fill(`{label} mode: `, SIZES.mode + grow), true, true),
			line(`{label} second 1: real players 1, viewers \{}, stats \{}`, false, false),
			line(fill(`{label} server: `, SIZES.server[seed] + grow), true, true),
			line(
				fill(`{label} Tread ms a Heartbeat by its place in the tick, `, SIZES.heartbeat[seed] + grow),
				false,
				true
			),
			line(fill(`{label} Tread ms a Heartbeat over every Heartbeat, `, SIZES.pooled + grow), false, true),
			line(fill(`{label} Tread tick stages a tick, `, SIZES.tick + grow), true, true),
			line(fill(`{label} counts, `, SIZES.counts + grow), true, true),
			line(fill(`{label} floors, upstream and stuck: `, SIZES.floors + grow), false, false),
			line(`{label} real player: {walked}`, true, false),
			line(fill(`{label} relay clocks, `, SIZES.clocks[seed] + grow), false, true),
			line(fill(`{label} group city: `, SIZES.city + grow), false, true),
			line(fill(`{label} group map: `, SIZES.map + grow), false, true),
			line("G8 body lenient late reveal: Bot1 sees Bot2 412.5 studs away for 2 relay ticks", false, false),
			line(fill(`{name} late reveals by the point that opened them: `, SIZES.byPoint[seed] + grow), true, true),
			line(fill(`{name} body lenient late reveals by distance, length and end: `, SIZES.byDistance), true, true),
			line(fill(`{name} reveal timing, real players 1: `, SIZES.timing), true, true),
			line(fill(probe, SIZES.probe[seed] + 2 * grow), true, true),
			line(fill(`{label} summary over `, SIZES.summary + grow), false, true),
		}

		table.move(seedLines, 1, #seedLines, #lines + 1, lines)
	end

	return lines
end

--[[
    The first line two texts differ at, with what each holds there
--]]

function HalvesLines.firstDifference(text: string, expected: string): string
	local got: { string } = string.split(text, "\n")
	local due: { string } = string.split(expected, "\n")

	for index: number = 1, math.max(#got, #due) do
		if got[index] ~= due[index] then
			return `line {index} read {got[index]}, where {due[index]} was due`
		end
	end

	return "no line"
end

return HalvesLines
