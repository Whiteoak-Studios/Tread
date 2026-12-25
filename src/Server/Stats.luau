--[[
    The server handle's stats read: Tread's aggregate numbers for the game
    to read once a second, with what each counter read at the read before
--]]

--!strict
local Stats = {}

local AntiEsp = require(script.Parent.AntiEsp)
local History = require(script.Parent.History)
local Npcs = require(script.Parent.Npcs)
local Owners = require(script.Parent.Characters.Owners)
local Queries = require(script.Parent.Characters.Queries)
local Relay = require(script.Parent.Relay)
local ServerTypes = require(script.Parent.Config.Types.Server)
local Slots = require(script.Parent.Slots)
local Store = require(script.Parent.Store)
local Tick = require(script.Parent.Tick)

local P95: number = 0.95 -- The share of a stage's times, or of the players' traffic, its p95 is at or above

type Key = ServerTypes.Key
type Self = ServerTypes.Server

-- One stage's times in a stats read, in seconds
type Times = {
	last: number,
	p95: number,
}

local Joined: { Key } = Store.joined
local ReportCounts: { [string]: number } = Store.reportCounts

-- What each counter read at the last stats read, and when it was
local ReadAt: number = os.clock()
local ReadTicks: number = 0
local ReadDropped: number = 0
local ReadStandIns: number = 0
local ReadLate: number = 0
local ReadSent: number = 0
local ReadCut: number = 0
local ReadCrowdRest: number = 0
local ReadBytes: number = 0
local ReadTests: number = 0
local ReadHidden: number = 0
local ReadFailOpens: number = 0
local ReadRelaySkipped: number = 0
local ReadRelayDropped: number = 0
local ReadOwnerFull: number = 0
local ReadOwnerAcks: number = 0
local ReadOwnerChecked: number = 0
local ReadOwnerMismatches: number = 0
local ReadWaited: number = 0
local ReadSliceCuts: number = 0
local ReadLeft: number = 0
local ReadOver: number = 0
local ReadHalved: number = 0
local ReadReports: { [string]: number } = {}

-- The value a share P95 of the samples are at or under, by nearest rank, 0 for none. It sorts the list in place
local function percentile(samples: { number }): number
	if #samples == 0 then
		return 0
	end

	table.sort(samples)

	return samples[math.ceil(#samples * P95)]
end

--- Tread's aggregate numbers, with no endpoint and no signal, for the game
--- to read once a second: each stage's last time and p95 over 10 s, the
--- anti-ESP stage's slices between ticks among them, the last time and
--- p95 over 10 s of Tread's work in each Heartbeat with the stages a game
--- added left out, the live characters, awake NPCs and bodies, the
--- history's bytes, the largest and p95 traffic to a player over the last
--- second, the sleeper and body pairs due and waiting untested, the
--- smoothed seconds from a relay tick's decode to the flush that sent its
--- blocks, and, as the change since the last read, the
--- ticks run and dropped, the relay ticks the relay skipped on catch-up
--- Heartbeats and as spread ticks a later tick came due over, stand-ins,
--- late commands, records sent and cut, the players held outside their
--- viewer's crowd cap, Tread's bytes out, the OwnerStates sent in full and
--- as acknowledgments, the compares against a client's check and those
--- that missed, anti-ESP's pair tests, the tests that left a pair hidden,
--- its fail-opens, its sleeper and body pair tests and the rays it cast,
--- the NPC steps npcs.budget made wait, the slices anti-ESP's deadline
--- cut, those whose deadline had passed when their tests began or before
--- their first test and, with antiEsp.whole on, also those whose timers,
--- walks or drains it stopped, the viewer turns relay.budget left, the
--- relay runs judged over it, those taken with the far rate under load
--- holding the farthest band lowered, and the reports by kind. With relay
--- workers it adds the held relay ticks' finishes' last time and p95
--- and, as the change since the last read, the rounds given up past
--- relay.timeout, and with relay.clocks on each of the relay's clock
--- sections' last time and p95. It holds no position and no name
--- The anti-ESP counters separate native rays, heightfield calls,
--- short circuits on contact and unresolved queries since the last read.
--- @method stats
--- @within Server
--- @return { [string]: any }

function Stats.stats(self: Self): { [string]: any }
	local now: number = Store.clock()
	local ran: number, dropped: number = Tick.counts()
	local sent: number, cut: number, _, crowdRest: number = Relay.counts()
	local players: number, awake: number = Queries.counts()
	local tests: number, hidden: number, failOpens: number = AntiEsp.counts()
	local calls: number, hits: number, failures: number = AntiEsp.terrain()
	local lyingTests: number, lyingWaiting: number = AntiEsp.lying()
	local full: number, acks: number, checked: number, mismatches: number = Owners.counts()
	local left: number, over: number, halved: number = Relay.caps()
	local waited: number = Npcs.waited()
	local sliceCuts: number = AntiEsp.cuts()

	local stages: { [string]: Times } = {}
	for _, stage: Tick.Stage in Tick.stages() do
		local times: { number } = table.move(stage.times, 1, stage.held, 1, {})
		stages[stage.name] = { last = stage.last, p95 = percentile(times) }
	end

	local frameLast: number, frameTimes: { number } = Tick.frameTimes()

	local traffic: { number } = {}
	for _, key: Key in Joined do
		local bytes: number = self._network.traffic(key)
		table.insert(traffic, bytes)
	end

	local trafficP95: number = percentile(traffic)
	local largest: number = traffic[#traffic] or 0

	local reports: { [string]: number } = {}
	for kind: string, total: number in ReportCounts do
		local before: number = ReadReports[kind] or 0
		reports[kind] = total - before
		ReadReports[kind] = total
	end

	local read: { [string]: any } = {
		seconds = now - ReadAt,
		stages = stages,
		frame = { last = frameLast, p95 = percentile(frameTimes) },
		ticks = ran - ReadTicks,
		dropped = dropped - ReadDropped,
		relaySkipped = Store.relaySkipped - ReadRelaySkipped,
		players = players,
		npcs = awake,
		bodies = Slots.count("Body"),
		standIns = Store.standIns - ReadStandIns,
		late = Store.late - ReadLate,
		recordsSent = sent - ReadSent,
		recordsCut = cut - ReadCut,
		crowdRest = crowdRest - ReadCrowdRest,
		bytesOut = Store.bytesOut - ReadBytes,
		ownerFull = full - ReadOwnerFull,
		ownerAcks = acks - ReadOwnerAcks,
		ownerChecked = checked - ReadOwnerChecked,
		ownerMismatches = mismatches - ReadOwnerMismatches,
		antiEspTests = tests - ReadTests,
		antiEspHidden = hidden - ReadHidden,
		antiEspFailOpens = failOpens - ReadFailOpens,
		antiEspLyingTests = lyingTests,
		antiEspLyingWaiting = lyingWaiting,
		antiEspRays = AntiEsp.rays(),
		antiEspTerrainCalls = calls,
		antiEspTerrainHits = hits,
		antiEspTerrainFailures = failures,
		antiEspCut = sliceCuts - ReadSliceCuts,
		npcsWaited = waited - ReadWaited,
		relayLeft = left - ReadLeft,
		relayOver = over - ReadOver,
		farHalved = halved - ReadHalved,
		trafficLargest = largest,
		trafficP95 = trafficP95,
		historyBytes = History.bytes(),
		relaySend = Store.send,
		reports = reports,
	}

	-- With workers, the held relay ticks' finishes beside the stages and the rounds given up
	if Store.relayTimeout > 0 then
		local finishes: Tick.Ring = Tick.finishes()
		local times: { number } = table.move(finishes.times, 1, finishes.held, 1, {})
		read.relayFinish = { last = finishes.last, p95 = percentile(times) }
		read.relayDropped = Store.relayDropped - ReadRelayDropped
		ReadRelayDropped = Store.relayDropped
	end

	-- With the relay's clocks, each section's newest run and p95 over its ring beside them
	if Store.relayClocks then
		local clocks: { [string]: Times } = {}
		for name: string, ring: Relay.ClockRing in Relay.clocks() do
			local times: { number } = table.move(ring.times, 1, ring.held, 1, {})
			clocks[name] = { last = ring.last, p95 = percentile(times) }
		end

		read.relayClocks = clocks
	end

	ReadAt = now
	ReadTicks = ran
	ReadDropped = dropped
	ReadStandIns = Store.standIns
	ReadLate = Store.late
	ReadSent = sent
	ReadCut = cut
	ReadCrowdRest = crowdRest
	ReadBytes = Store.bytesOut
	ReadOwnerFull = full
	ReadOwnerAcks = acks
	ReadOwnerChecked = checked
	ReadOwnerMismatches = mismatches
	ReadTests = tests
	ReadHidden = hidden
	ReadFailOpens = failOpens
	ReadRelaySkipped = Store.relaySkipped
	ReadWaited = waited
	ReadSliceCuts = sliceCuts
	ReadLeft = left
	ReadOver = over
	ReadHalved = halved

	return read
end

return Stats
