--[[
    A BenchWorkers half's window prints its server, two Heartbeat, tick
    stage, counts, G4 and relay clock lines in order, word for word, one
    with no clocks has none, and a step half's adds its real player's
--]]

--!strict
local Window = require("../../Fixtures/DevStep/Window")

local LABEL: string = "Bots S4/workers seed 1"
local STEP_LABEL: string = "Bots S4/before seed 1" -- A step benchmark half's, which tracks its real player

-- A step half's real player's line, worked by hand from its walk of 12.5 studs out and 40.25 walked
local PLAYER: string =
	`{STEP_LABEL} real player: 12.50 studs from the load's point as the window opened, 40.25 walked in it`
local BY_PLACE: string = "Tread ms a Heartbeat by its place in the tick, p50/p95, less the bots' stage"
local POOLED: string = "Tread ms a Heartbeat over every Heartbeat, less the bots' stage"
local SUMMED: string = "decode + simulate + npcs + history + relay + finish"
local ACROSS: string = "delivery and back across a worker's clock and the main thread's"
local CUT: string = "40 records cut over the window, floors and fills together" -- G4's line's records cut
local UPSTREAM: string = "upstream B a second p50/p95/largest, real players 150.000/250.000/250.000"
local EVERY_BODY: string = "stuck reports of every body, real players and NPCs too"
local STUCK: string = `{EVERY_BODY}, where a group line counts its bots' alone`
local SEPARATOR: string = "; " -- Between the parts of one line
local PLAYER_LINE: number = 7 -- A step half's real player's place among its lines, after the counts' and G4's

-- Each line's parts worked by hand from the window's figures, by nearest rank: of two values, p50 is the first and
-- p95 and p99 the second, of four, p50 the second and p95 and p99 the fourth, and of the eight Heartbeats less the
-- bots' stage, 3, 2, 1, 5, 3, 0.5, 0.25 and 0.25 ms, p50 the fourth smallest, 1, and p95 and p99 the eighth, 5
local PARTS: { { string } } = {
	{
		`{LABEL} server: 64 Heartbeats a second`,
		"frame ms p50/p95/p99 17/20/20",
		"server FPS p10 50",
		"Stats.HeartbeatTime p50/p95/p99 0.005/0.007/0.007",
		"Stats.PhysicsStepTime p50/p95/p99 0.002/0.004/0.004",
		"Stats.DataSendKbps p50/p95/p99 3.5/3.75/3.75",
	},
	{
		`{LABEL} {BY_PLACE}: the tick's Heartbeat 3.000/5.000 with the bots' stage 1.000/1.000 over 2`,
		"the one after 2.000/3.000 with the bots' stage 0.000/0.000 over 2",
		"the one after that 0.500/1.000 with the bots' stage 0.000/0.000 over 2",
		"later 0.250/0.250 with the bots' stage 0.000/0.000 over 2",
		"2 rounds in by the next Heartbeat, 0 later",
		"1 Heartbeats not read",
	},
	{
		`{LABEL} {POOLED}, p50/p95/p99 1.000/5.000/5.000 over 8 Heartbeats`,
		"0 ticks deferred, 0 fallbacks",
		"incomplete (1 lost), retained only: mean/max ms 1.875/5.000, 0 past 1/60 s, longest 0",
	},
	{
		`{LABEL} Tread tick stages a tick, {SUMMED}, ms p50/p95/p99 4.000/6.000/6.000`,
		"2 ticks",
		"antiEsp p95 ms beside them, p50/p95/p99 over the reads 0.625/0.875/0.875",
		"the finish alone ms p50/p95/p99 1.500/2.500/2.500 over 2 held ticks",
		"0 rounds dropped",
	},
	{
		`{LABEL} counts, p50/p95/p99 over the reads: recordsSent a relay run 100.000/140.000/140.000`,
		"recordsCut a relay run 0.000/2.000/2.000",
		"bytesOut a relay run 2000.000/2400.000/2400.000",
		"antiEspTests a tick 50.000/70.000/70.000",
	},
	{
		-- The totals of the reads' 0 and 40 records cut, 0 and 6 turns left, 2 and 0 ticks skipped and 2 and 0
		-- halvings, then the upstream's two reads at p50, p95 and largest, and the two reads' 40 and 20 stuck reports
		`{LABEL} floors, upstream and stuck: {CUT}, so at most 40 floor violations`,
		"6 viewer turns the relay left, 2 relay ticks skipped, 2 far halvings, 0 rounds dropped",
		`{UPSTREAM}, the largest bot each read 400.000/600.000/600.000`,
		`{STUCK}: 60 over the window in 2 seconds, the first second 1 and the last 2`,
	},
	{
		`{LABEL} relay clocks, ms p50/p95/p99 over the reads, {ACROSS}: head 0.250/0.500/0.500`,
		"back 1.000/2.000/2.000",
	},
}

return function (): (boolean, string | nil)
	local Run: any = Window.run()
	local expected: { string } = {}
	for _, parts: { string } in PARTS do
		table.insert(expected, table.concat(parts, SEPARATOR))
	end

	-- 1) Every line in order, word for word
	local lines: { string } = Run.lines(LABEL, Window.taken())
	if #lines ~= #expected then
		return false, `The window printed {#lines} lines, not {#expected}`
	end

	for index: number, line: string in expected do
		if lines[index] ~= line then
			return false, `The window's line {index} read:\n{lines[index]}\nnot:\n{line}`
		end
	end

	-- 2) Reads with no clocks: every line but the clocks' alone
	local plain: any = Window.taken()
	plain.samples["clock headMs"] = nil
	plain.samples["clock backMs"] = nil

	local unclocked: { string } = Run.lines(LABEL, plain)
	if #unclocked ~= #expected - 1 or unclocked[#unclocked] ~= expected[#expected - 1] then
		return false, `A window with no clocks printed {#unclocked} lines, ending:\n{unclocked[#unclocked]}`
	end

	-- 3) A step half's window: the same lines with its real player's between the counts' and the clocks'
	local stepped: any = Window.taken()
	stepped.walked = { from = 12.5, moved = 40.25 }

	local half: { string } = Run.lines(STEP_LABEL, stepped)
	if
		#half ~= #expected + 1
		or half[PLAYER_LINE] ~= PLAYER
		or string.find(half[PLAYER_LINE + 1], `{STEP_LABEL} relay clocks, `, 1, true) ~= 1
	then
		local player: string? = half[PLAYER_LINE]

		return false, `A step half's window printed {#half} lines, its real player's:\n{player}\nnot:\n{PLAYER}`
	end

	return true, nil
end
