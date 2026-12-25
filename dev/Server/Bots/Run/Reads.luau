--[[
    What a window takes from each read of Tread's stats: the configured
    counts, verdict memory's, anti-ESP's near rechecks, the relay clocks,
    the upstream bytes and the stuck reports
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Stages = require(Packages.Tread.Server.Stages)

local Frames = require(ReplicatedStorage.Shared.Dev.Frames)
local Lists = require(script.Parent.Lists)
local Types = require(ServerScriptService.Server.Bots.Config.Types.Run)

local COUNTS: { string } = require(ServerScriptService.Server.Bots.Config).tick.counts
local RELAY_COUNTS: { string } = require(ServerScriptService.Server.Bots.Config).tick.relayCounts
local MILLISECONDS: number = Frames.MILLISECONDS -- A second's, which stage times print in
local MEASURED: { [string]: string } = {
	recordsSent = "measuredRecordsSent",
	recordsCut = "measuredRecordsCut",
	bytesOut = "measuredBytesOut",
}

type Counts = Stages.Counts
type Memory = Types.Memory
type Near = Types.Near
type Samples = Types.Samples
type Stuck = Types.Stuck

local Reads = {}

--[[
    Adds the relay's own counts to the dev read and takes each rate on
    its own clock. A window measures the work of whole runs when they
    end, even in a read with no new tick. Its raw stats keep every partial
    count. A standalone read with no split across intervals may give
    its starts directly. No work per run is inferred from skips
--]]

function Reads.counts(stats: { [string]: any }, samples: Samples, previous: Counts?, current: Counts?)
	local ticks: any = stats.ticks
	if type(ticks) ~= "number" then
		return
	end

	if previous and current then
		ticks = current.steps - previous.steps
		stats.relayOpportunities = current.opportunities - previous.opportunities
		stats.relayStarts = current.starts - previous.starts
		stats.relayCompleted = current.completed - previous.completed
		stats.relayDropped = current.dropped - previous.dropped
		stats.relayMeasured = current.measured - previous.measured
		stats.measuredRecordsSent = current.recordsSent - previous.recordsSent
		stats.measuredRecordsCut = current.recordsCut - previous.recordsCut
		stats.measuredCrowdRest = current.crowdRest - previous.crowdRest
		stats.measuredBytesOut = current.bytesOut - previous.bytesOut
	end

	local measured: any = stats.relayMeasured or stats.relayStarts
	local runs: number = type(measured) == "number" and measured or 0
	for _, name: string in COUNTS do
		local count: any = stats[name]
		local over: number = ticks
		if table.find(RELAY_COUNTS, name) then
			count = stats[MEASURED[name]] or count
			over = runs
		end

		if type(count) == "number" and over > 0 then
			Lists.push(samples, name, count / over)
		end
	end

	-- Each viewer's turn adds its candidates past the cap's size, so a relay run's is those pairs over every viewer
	local rest: any = stats.measuredCrowdRest or stats.crowdRest
	if type(rest) == "number" and runs > 0 then
		Lists.push(samples, "crowdRest", rest / runs)
	end

	local rays: any = stats.antiEspRays
	if type(rays) == "number" and ticks > 0 then
		Lists.push(samples, "antiEspRays", rays / ticks)
	end
end

--[[
    A read of verdict memory's running totals pushed onto rates as each
    one's change since the window's last read over the read's ticks, the
    tests a kept answer settled as antiEspKept and the rays a kept box
    blocked as antiEspBoxRays, and kept as the last read. A read with no
    ticks pushes neither, as Run.counts leaves out its rays
--]]

function Reads.memory(last: Memory, kept: number, boxRays: number, ticks: any, rates: Samples)
	if type(ticks) == "number" and ticks > 0 then
		Lists.push(rates, "antiEspKept", (kept - last.kept) / ticks)
		Lists.push(rates, "antiEspBoxRays", (boxRays - last.boxRays) / ticks)
	end

	last.kept = kept
	last.boxRays = boxRays
end

--[[
    A read of anti-ESP's near hidden rechecks pushed onto rates: their
    change since the window's last read over the read's seconds as
    antiEspNearRechecks, and only for a read that had any, the change in
    their summed gaps over that change, in milliseconds, as antiEspNearGap,
    the totals then kept as the last read. A read with no seconds pushes no
    rate
--]]

function Reads.near(last: Near, checks: number, seconds: number, readSeconds: any, rates: Samples)
	local rechecks: number = checks - last.checks
	if type(readSeconds) == "number" and readSeconds > 0 then
		Lists.push(rates, "antiEspNearRechecks", rechecks / readSeconds)
	end

	if rechecks > 0 then
		Lists.push(rates, "antiEspNearGap", (seconds - last.seconds) / rechecks * MILLISECONDS)
	end

	last.checks = checks
	last.seconds = seconds
end

--[[
    A stats read's relay clocks pushed onto samples, each section's newest
    run in milliseconds as clock <name>Ms. A read with relay.clocks off
    carries none and pushes nothing
--]]

function Reads.clocks(stats: { [string]: any }, samples: Samples)
	local clocks: any = stats.relayClocks
	if type(clocks) ~= "table" then
		return
	end

	for name: string, times: any in clocks do
		Lists.push(samples, `clock {name}Ms`, times.last * MILLISECONDS)
	end
end

-- A key's bytes in since its last read, nil for one first seen, and its total kept for the next
local function bytesSince(seen: { [any]: number }, key: any, bytesIn: (key: any) -> number): number?
	local now: number = bytesIn(key)
	local last: number? = seen[key]
	seen[key] = now

	if last == nil then
		return nil
	end

	return now - last
end

--[[
    A read of the bytes each real player and bot sent on Tread's scope, as
    Volt counts them in, pushed onto samples a second over the read's own
    seconds: each real player's change since its last read as
    upstreamBytes, and the largest bot's as botUpstreamBytes. A key first
    seen, or a read with no seconds, as no stats gives, only keeps totals
--]]

function Reads.upstream(
	seen: { [any]: number },
	players: { any },
	bots: { any },
	bytesIn: (key: any) -> number,
	stats: { [string]: any }?,
	samples: Samples
)
	local seconds: any = stats and stats.seconds
	local timed: boolean = type(seconds) == "number" and seconds > 0

	for _, player: any in players do
		local sent: number? = bytesSince(seen, player, bytesIn)
		if sent and timed then
			Lists.push(samples, "upstreamBytes", sent / seconds)
		end
	end

	local largest: number? = nil
	for _, bot: any in bots do
		local sent: number? = bytesSince(seen, bot, bytesIn)
		if sent and timed then
			largest = math.max(largest or sent, sent)
		end
	end

	if largest then
		Lists.push(samples, "botUpstreamBytes", largest / seconds)
	end
end

--[[
    A read of the stats' reports added to the window's stuck reports, the
    read counted from 1: its stuck reports, which Tread raises for every
    body, real players' and NPCs' too, into the sum, and a read holding
    any as the last, the first too while none came before, and one more
--]]

function Reads.stuck(stuck: Stuck, reports: any)
	stuck.reads += 1

	local count: any = type(reports) == "table" and reports.stuck
	if type(count) ~= "number" or count <= 0 then
		return
	end

	stuck.total += count
	stuck.seconds += 1
	stuck.last = stuck.reads

	if stuck.first == 0 then
		stuck.first = stuck.reads
	end
end

return Reads
