--[[
    The figures a run's window carries by the names the step benchmark's
    table reads, each a percentile or a sum of what the window took
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Relay = require(Packages.Tread.Server.Relay)

local Common = require(script.Parent.Common)
local Compare = require(ServerScriptService.Server.Bots.Compare)
local Frames = require(ReplicatedStorage.Shared.Dev.Frames)
local Lists = require(script.Parent.Lists)
local Rings = require(script.Parent.Rings)
local Types = require(ServerScriptService.Server.Bots.Config.Types.Run)

local FPS: number = require(ServerScriptService.Server.Bots.Config).fps
local TICK_STAGES: { string } = require(ServerScriptService.Server.Bots.Config).tick.stages
local BESIDE: string = require(ServerScriptService.Server.Bots.Config).tick.beside
local MILLISECONDS: number = Frames.MILLISECONDS -- A second's, which stage times print in
local P50: number = 0.5
local P95: number = 0.95
local P99: number = 0.99
local FINISH: string = "finish" -- What the lines call the relay's finish, which a held tick's sum takes
local PLACES: { string } = Common.PLACES

type Figures = Compare.Figures
type Samples = Types.Samples
type Taken = Types.Taken
type Walked = Types.Walked

local Figures = {}

-- Puts a list's value at a share under a name, unless the list has none
local function put(figures: Figures, name: string, values: { number }?, share: number)
	if values and #values > 0 then
		figures[name] = Frames.percentile(values, share)
	end
end

-- Puts a list's sum under a name, unless there is no list
local function total(figures: Figures, name: string, values: { number }?)
	if values then
		figures[name] = Lists.sum(values)
	end
end

--[[
    The figures a window's lines carry, by the names the step benchmark's
    table reads: any real player's distance and walk, the frames, Tread's
    time on the place in the tick with the largest p95 with the bots' stage
    there and on each of the first three places, the ticks deferred and the
    split's fallbacks, any frame holding a tick, the tick total, each stage,
    the finish, the send time, anti-ESP's figures, verdict memory's, the near
    rechecks' and any workers', the frame caps' counts, the counts with the
    crowd cap's rest a relay run, the viewer's bytes, any OwnerState sends
    and checks, the commands lazy decode skipped and any relay clocks. One
    with no samples is left out
--]]

function Figures.figures(taken: Taken): Figures
	local figures: Figures = {}
	local frames: { number } = taken.sampled.frames
	local samples: Samples = taken.samples

	local rates: { number } = {}
	for _, frame: number in frames do
		table.insert(rates, MILLISECONDS / frame)
	end

	if taken.elapsed > 0 then
		figures.heartbeats = #frames / taken.elapsed
	end

	local walked: Walked? = taken.walked
	if walked then
		figures.playerFrom = walked.from
		figures.playerMoved = walked.moved
	end

	put(figures, "fps", rates, FPS)
	put(figures, "frameP50", frames, P50)
	put(figures, "frameP95", frames, P95)

	local pooled: { number } = Rings.pooled(taken.readout)
	if #pooled > 0 or taken.readout.lost > 0 then
		figures.pooledCount = #pooled
		figures.pooledLost = taken.readout.lost
	end

	if #pooled > 0 then
		local cost: Lists.Cost = Lists.cost(pooled, taken.readout.gaps)
		figures.pooledMean = cost.mean
		figures.pooledMax = cost.maximum
		figures.pooledOver = cost.over
		figures.pooledLongest = cost.longest
		put(figures, "pooledP50", pooled, P50)
		put(figures, "pooledP95", pooled, P95)
		put(figures, "pooledP99", pooled, P99)
	end

	-- The heaviest place in the tick is the one whose p95 of Tread's time is largest, the first of any that tie
	local tread: { { number } }, bots: { { number } } = Lists.byPlace(taken.readout)
	local heaviest: number = 0
	local largest: number = 0
	for place: number = 1, #PLACES do
		local own: { number } = tread[place]
		local p95: number = Frames.percentile(own, P95)
		if #own > 0 and (heaviest == 0 or p95 > largest) then
			heaviest, largest = place, p95
		end
	end

	if heaviest > 0 then
		put(figures, "treadP50", tread[heaviest], P50)
		figures.treadP95 = largest
		put(figures, "botsP50", bots[heaviest], P50)
		put(figures, "botsP95", bots[heaviest], P95)
	end

	-- Tread's time on each place in the tick but the last, which gathers every later one
	for place: number = 1, #PLACES - 1 do
		put(figures, `place{place}P50`, tread[place], P50)
		put(figures, `place{place}P95`, tread[place], P95)
	end

	local flags: { number } = taken.readout.flags
	if #flags > 0 then
		figures.deferred, figures.fallbacks = Rings.deferrals(flags)
	end

	put(figures, "tickFrameP50", taken.sampled.tickFrames, P50)
	put(figures, "tickFrameP95", taken.sampled.tickFrames, P95)
	put(figures, "tickP50", taken.totals, P50)
	put(figures, "tickP95", taken.totals, P95)

	for _, stage: string in TICK_STAGES do
		put(figures, stage, samples[`{stage}Ms`], P50)
	end

	put(figures, FINISH, taken.finishes, P50)

	-- The send time, a smoothed level in seconds at each read, at p50 over the reads in milliseconds
	local send: { number }? = samples.relaySend
	if send and #send > 0 then
		figures.relaySend = Frames.percentile(send, P50) * MILLISECONDS
	end

	put(figures, BESIDE, samples[`{BESIDE}P95Ms`], P50)
	put(figures, "antiEspTests", taken.rates.antiEspTests, P50)
	put(figures, "antiEspRays", taken.rates.antiEspRays, P50)
	put(figures, "antiEspKept", taken.rates.antiEspKept, P50)
	put(figures, "antiEspBoxRays", taken.rates.antiEspBoxRays, P50)
	total(figures, "antiEspHidden", samples.antiEspHidden)
	put(figures, "antiEspNearRechecks", taken.rates.antiEspNearRechecks, P50)
	put(figures, "antiEspNearGap", taken.rates.antiEspNearGap, P50)
	total(figures, "antiEspFailOpens", samples.antiEspFailOpens)
	total(figures, "dropped", samples.dropped)
	total(figures, "relaySkipped", samples.relaySkipped)
	total(figures, "npcsWaited", samples.npcsWaited)
	total(figures, "antiEspCut", samples.antiEspCut)
	total(figures, "relayLeft", samples.relayLeft)
	total(figures, "relayOver", samples.relayOver)
	total(figures, "farHalved", samples.farHalved)
	put(figures, "records", taken.rates.recordsSent, P50)
	put(figures, "recordsCut", taken.rates.recordsCut, P50)
	put(figures, "crowdRest", taken.rates.crowdRest, P50)
	put(figures, "bytes", taken.rates.bytesOut, P50)
	-- The server report keeps the order in which real viewers were read
	local rolling: { number }? = samples.viewerBytes and table.clone(samples.viewerBytes)
	put(figures, "viewerP50", rolling, P50)
	put(figures, "viewerP95", rolling, P95)
	total(figures, "ownerFull", samples.ownerFull)
	total(figures, "ownerAcks", samples.ownerAcks)
	total(figures, "ownerChecked", samples.ownerChecked)
	total(figures, "ownerMismatches", samples.ownerMismatches)
	figures.skipped = taken.skipped

	for _, name: string in Relay.CLOCKS do
		local times: { number }? = samples[`clock {name}Ms`]
		put(figures, `clock {name} p50`, times, P50)
		put(figures, `clock {name} p95`, times, P95)
	end

	return figures
end

return Figures
