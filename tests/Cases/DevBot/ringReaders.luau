--[[
    The bot harness's readers of a real tick loop's rings through its held
    ticks and its deferred ones: the newest settled tick, totals and finishes
    by tick, each Heartbeat with the bots' stage where it ran, and pooled
--]]

--!strict
local Environment = require("../../Environment")
local Frames = require("../../Fixtures/Server/Frames")
local Harness = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local RUN: string = "dev/Server/Bots/Run.luau"
local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local RATE: number = 20
local CATCH_UP: number = 2
local START: number = 0.25 -- The first Heartbeat's share of a tick, so no later one lands on a tick's edge
local CALM: { number } = { 0.25, 0.25, 0.5 } -- A calm tick's three Heartbeats' shares, the tick beginning in the last
local HELD_TICKS: number = 4 -- Run with the split off, each relay round held and released at the next Heartbeat
local DEFERRED_TICKS: number = 2 -- Run with it on after them, each calm by then, so each defers
local TAIL: number = 0.125 -- A last Heartbeat's share, short of the next tick, so the newest round has one after it
local MILLISECONDS: number = 1000
local SUMMED: { string } = { "decode", "simulate", "npcs", "history", "relay" } -- The bot harness's tick stages
local BOTS: string = "bots"

-- Each Heartbeat's flags from the second, as a sum of Tick's, ticked 1, held 2, polled 4, released 8, deferred 16: the
-- held ticks each on the third Heartbeat of three and released on the next, then the deferred ticks' early part, rest
-- and release, and the tail
local FLAGS: string = "0,0,3,12,0,3,12,0,3,12,0,3,12,0,1,18,12,1,18,12,0"

-- The newest settled tick after each Heartbeat from the first, a tick held or deferred counted only once released
local SETTLED: string = "0,0,0,0,1,1,1,2,2,2,3,3,3,4,4,4,4,5,5,5,6,6"

-- The Heartbeats the bots' stage ran in, by the loop's count: each the one its tick's round was released in
local BOTS_BEATS: string = "5,8,11,14,18,21"

--[[
    A ring's times summed by the tick each ran on, from the first to the newest
    given
--]]

local function byTick(ring: any, newest: number, into: { number })
	for index: number = 1, ring.held do
		local tick: number = ring.ticks[index]
		if tick >= 1 and tick <= newest then
			into[tick] += ring.times[index]
		end
	end
end

return function (): (boolean, string | nil)
	-- A loop of the bot harness's stages, anti-ESP between them, the relay holding each tick with a poll released at
	-- the next Heartbeat and an early part, and the bots' stage after it
	local globals: any = Environment.load(GLOBALS)
	local frames: Frames.Frames = Frames.new(globals)
	local Tick: any = globals.require(globals.game:GetService("ReplicatedStorage").Packages.Tread.Server.Tick)

	-- A stage that does nothing
	local function idle(_: number) end

	local stages: { any } = {}
	for _, name: string in SUMMED do
		table.insert(stages, { name = name, run = idle })
	end

	-- Anti-ESP just before the relay, the last of them, as the server lays its stages out
	table.insert(stages, #stages, { name = "antiEsp", between = true, run = idle })
	stages[#stages].early = idle
	stages[#stages].run = function (_: number)
		Tick.hold(function (): boolean
			return true
		end)
	end

	table.insert(stages, { name = BOTS, run = idle })

	-- The bot harness's Run over stand-ins for the dev game and its fleet, reading this loop
	local loaded: Harness.Loaded = Harness.load()
	local server: any = loaded.game:GetService("ServerScriptService").Server
	local packages: any = loaded.game:GetService("ReplicatedStorage").Packages
	local results: { [any]: any } =
		{ [server.Game] = {}, [server.Bots.Fleet] = {}, [packages.Tread.Server.Tick] = Tick }
	local Run: any = Kit.loader(loaded.game, { [server.Bots.Run] = RUN }, results, loaded.require)(server.Bots.Run)

	Tick.start(RATE, CATCH_UP, stages)

	local settled: { number } = {}

	-- One Heartbeat of a share of a tick, keeping the newest settled tick after it
	local function beat(share: number)
		frames:run(share / RATE)
		table.insert(settled, Run.settled())
	end

	beat(START)
	local readout: any = { times = {}, flags = {}, bots = {}, through = Tick.heartbeats().count, lost = 0 }

	for tick: number = 1, HELD_TICKS + DEFERRED_TICKS do
		Tick.useSplit(tick > HELD_TICKS)
		for _, share: number in CALM do
			beat(share)
		end
	end

	-- The last deferred tick's rest and its release, as the next tick's first two Heartbeats would run them
	beat(CALM[1])
	beat(CALM[2])
	beat(TAIL)

	local botsStage: any = nil
	for _, stage: any in Tick.stages() do
		if stage.name == BOTS then
			botsStage = stage
		end
	end

	Run.takeBeats(readout, Tick.heartbeats(), botsStage)

	-- 1) The loop held, then deferred, as laid out, and the newest settled tick waited out each hold and deferral
	local flags: string = table.concat(readout.flags, ",")
	if flags ~= FLAGS then
		return false, `The loop's Heartbeats were flagged {flags}, not {FLAGS}`
	elseif table.concat(settled, ",") ~= SETTLED then
		return false, `The newest settled tick read {table.concat(settled, ",")} Heartbeat by Heartbeat, not {SETTLED}`
	end

	-- 2) The bots' stage ran in each release's Heartbeat, and the readout took its time there and nowhere else
	local first: number = readout.through - #readout.times
	local inBeat: { [number]: number } = {}
	local beats: { number } = {}
	for index: number = 1, botsStage.held do
		inBeat[botsStage.beats[index]] = botsStage.times[index]
		table.insert(beats, botsStage.beats[index])
	end

	table.sort(beats)
	if table.concat(beats, ",") ~= BOTS_BEATS then
		return false, `The bots' stage ran in Heartbeats {table.concat(beats, ",")}, not {BOTS_BEATS}`
	end

	local pooled: { number } = Run.pooled(readout)
	for index: number, time: number in readout.times do
		local count: number = first + index
		local bots: number = inBeat[count] or 0
		if readout.bots[index] ~= bots then
			return false, `Heartbeat {count} took the bots' stage at {readout.bots[index]} s, not {bots}`
		elseif pooled[index] ~= (time - bots) * MILLISECONDS then
			return false, `Heartbeat {count} pooled at {pooled[index]} ms, not its time less the bots' stage`
		end
	end

	-- 3) Every round in by the next Heartbeat, the two deferred ticks with no fallback
	local inTime: number, late: number = Run.rounds(readout.flags)
	local deferred: number, fallbacks: number = Run.deferrals(readout.flags)
	if inTime ~= HELD_TICKS + DEFERRED_TICKS or late ~= 0 then
		return false, `The rounds read {inTime} in by the next Heartbeat and {late} later`
	elseif deferred ~= DEFERRED_TICKS or fallbacks ~= 0 then
		return false, `The split read {deferred} ticks deferred and {fallbacks} fallbacks`
	end

	-- 4) Each tick's summed stages with its finish, and the finishes alone, held and deferred ticks alike
	local ticks: number = HELD_TICKS + DEFERRED_TICKS
	local due: { number } = table.create(ticks, 0)
	for _, stage: any in Tick.stages() do
		if table.find(SUMMED, stage.name) then
			byTick(stage, ticks, due)
		end
	end

	byTick(Tick.finishes(), ticks, due)

	local totals: { number } = Run.tickTotals(Tick.stages(), ticks, Tick.finishes(), Run.settled())
	if table.concat(totals, ",") ~= table.concat(due, ",") then
		return false, `The tick totals read {table.concat(totals, ",")} s, not {table.concat(due, ",")}`
	elseif #Run.finishTimes(Tick.finishes(), 0, ticks) ~= ticks then
		return false, `The finishes alone were {#Run.finishTimes(Tick.finishes(), 0, ticks)}, not one a held tick`
	end

	return true, nil
end
