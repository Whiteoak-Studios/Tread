--[[
    A dev window's visibility, placement and submitted block counts. Sampling
    reads the anti-ESP pairs without advancing the server's stats
--]]

--!strict
--!native
local Anti = require(script.Parent.AntiEsp.Store)
local Block = require(script.Parent.Parent.Codec.Block)
local Constants = require(script.Parent.Parent.Constants)
local Delivery = require(script.Parent.Relay.Turn.Delivery)
local Relay = require(script.Parent.Relay.Store)
local ServerTypes = require(script.Parent.Config.Types.Server)
local Store = require(script.Parent.Store)

local MS: number = 1000 -- A second's milliseconds
local LAST: number = 2000 -- The last millisecond bucket, also holding every older sample
local BANDS: { string } = { "hiddenNear", "hiddenFar", "visibleNear", "visibleFar" }
local P50: number = 0.5
local P95: number = 0.95
local P99: number = 0.99

type Key = ServerTypes.Key
type Counts = { [string]: number }
type Ages = {
	bins: { number },
	count: number,
	overflow: number,
	max: number,
}

type Traffic = {
	blocks: number,
	bytes: number,
	withheld: number,
	reveals: number,
	full: number,
	delta: number,
	deltaBytes: number,
	past: number,
}

local AgesByBand: { Ages } = {}
local Samples: number = 0
local HoldSamples: number = 0
local FailedSamples: number = 0
local Unchecked: number = 0
local PendingWorkers: number = 0
local Before: number = 0 -- The fail-open count when the window opened

local Diagnostics = {}

-- Totals across the recipients of one kind, a copy to a watcher counted as its own
local function traffic(): Traffic
	return { blocks = 0, bytes = 0, withheld = 0, reveals = 0, full = 0, delta = 0, deltaBytes = 0, past = 0 }
end

local Real: Traffic = traffic()
local Bot: Traffic = traffic()
local Decoded: Block.Block = Block.new()

-- One submitted block, before a tap expands its changes. The history a reveal carries is separate from its record
local function readBlock(keys: { Key }, data: buffer, withheld: boolean)
	local block: Block.Block = Decoded
	Block.read(data, block)

	local past: number = 0
	for index: number = 1, block.revealCount do
		past += block.reveals[index].pastCount or 0
	end

	local bytes: number = 0
	for index: number = 1, block.changeCount do
		bytes += block.changeLengths[index]
	end

	for _, key: Key in keys do
		local totals: Traffic = typeof(key) == "Instance" and Real or Bot
		totals.blocks += 1
		totals.bytes += buffer.len(data)
		totals.reveals += block.revealCount
		totals.full += block.recordCount
		totals.delta += block.changeCount
		totals.deltaBytes += bytes
		totals.past += past
		if withheld then
			totals.withheld += 1
		end
	end
end

--[[
    Begins a fresh window. A worker round already out belongs to the old
    window for placements. Its blocks count when they are handed to Volt
--]]

function Diagnostics.start()
	if Delivery.on then
		error("A diagnostic window is already open", 2)
	end

	for index: number = 1, #BANDS do
		AgesByBand[index] = { bins = table.create(LAST + 1, 0), count = 0, overflow = 0, max = 0 }
	end

	Samples = 0
	HoldSamples = 0
	FailedSamples = 0
	Unchecked = 0
	PendingWorkers = 0
	Before = Anti.failOpens
	Anti.holds = 0
	Anti.checkBands = table.create(Anti.pairTop) :: { [number]: boolean? }
	Real = traffic()
	Bot = traffic()
	Store.readBlock = readBlock
	Delivery.reset(true, Relay.run + 1)
end

-- One active player pair's time since its last test, in milliseconds, by that test's distance and the current verdict
local function record(near: boolean, hidden: boolean, age: number)
	local index: number = near and 1 or 2
	if not hidden then
		index += 2
	end

	local ages: Ages = AgesByBand[index]
	local bin: number = math.min(math.round(age), LAST) + 1
	ages.bins[bin] += 1
	ages.count += 1
	ages.max = math.max(ages.max, age)
	if age > LAST then
		ages.overflow += 1
	end
end

--[[
    Samples player pairs asked or kept in the current round. An age starts
    only with a test in the window on this life and schedule. A hold or
    fail-open is visible. A failed-open pair may never have had a test
--]]

function Diagnostics.sample()
	local bands: { [number]: boolean? }? = Anti.checkBands
	if not bands then
		return
	end

	-- The schedule's clock continues through a held relay round even when no slice can run
	local now: number = Store.clock()
	Samples += 1
	local mixed: boolean = Anti.holding and not Anti.ran
	for pair: number = 1, Anti.pairTop do
		local sight: number = Anti.pairSights[pair]
		if sight == Anti.NONE or Anti.pairLying[pair] then
			continue
		end

		-- A serial ask can open a round before the workers return. Use the last known active set of
		-- those workers alone until the front has their marks, and report how often this was needed.
		local pending: boolean = Anti.pairAsked[pair] ~= Anti.round
		if pending then
			if not mixed or Anti.pairAsked[pair] ~= Anti.round - 1 then
				continue
			end
			local key: Key = Anti.sights[sight].viewer.key
			if (Relay.homes[key] or 0) == 0 then
				continue
			end
		end

		local at: number = Anti.pairSlots[pair] + 1
		if Anti.kindOf[at] ~= Anti.PLAYER or Anti.pairLives[pair] ~= Anti.lifetime[at] then
			continue
		end

		if pending then
			PendingWorkers += 1
		end
		local verdict: number = Anti.pairVerdicts[pair]
		if verdict == Anti.HOLD then
			HoldSamples += 1
		elseif verdict == Anti.FAIL_OPEN then
			FailedSamples += 1
		end

		local near: boolean? = bands[pair]
		if near == nil then
			Unchecked += 1
		else
			record(near, verdict >= Anti.HIDDEN, math.max(now - Anti.pairChecked[pair], 0) * MS)
		end
	end
end

-- Ends collection, also safe after a window that failed
function Diagnostics.stop()
	Anti.checkBands = nil
	Store.readBlock = nil
	Delivery.reset(false, 0)
	table.clear(AgesByBand)
end

-- Nearest rank in rounded milliseconds, with count and overflow reported beside each series
local function percentile(ages: Ages, share: number): number
	local rank: number = math.ceil(ages.count * share)
	for index: number, count: number in ages.bins do
		rank -= count
		if rank <= 0 then
			return index - 1
		end
	end

	return LAST
end

-- Each recipient kind's submitted payloads, excluding any transport framing
local function totals(counts: Counts, prefix: string, group: Traffic)
	counts[`{prefix}Blocks`] = group.blocks
	counts[`{prefix}Bytes`] = group.bytes
	counts[`{prefix}Withheld`] = group.withheld
	counts[`{prefix}Reveals`] = group.reveals
	counts[`{prefix}Full`] = group.full
	counts[`{prefix}FullBytes`] = group.full * Constants.RECORD_BYTES
	counts[`{prefix}Delta`] = group.delta
	counts[`{prefix}DeltaBytes`] = group.deltaBytes
	counts[`{prefix}Past`] = group.past
	counts[`{prefix}PastBytes`] = group.past * Constants.PAST_BYTES
end

-- Ends a window and returns its aggregate counts. A closed window has no measurements
function Diagnostics.finish(): Counts
	if not Delivery.on then
		return {}
	end

	local counts: Counts = {
		samples = Samples,
		holdSamples = HoldSamples,
		failOpenSamples = FailedSamples,
		uncheckedSamples = Unchecked,
		pendingWorkerSamples = PendingWorkers,
		holds = Anti.holds,
		failOpens = Anti.failOpens - Before,
		floorPlaced = Delivery.floorPlaced,
		floorCut = Delivery.floorCut,
		fillPlaced = Delivery.fillPlaced,
		fillCut = Delivery.fillCut,
		forcedReveals = Delivery.forcedReveals,
	}

	for index: number, prefix: string in BANDS do
		local ages: Ages = AgesByBand[index]
		counts[`{prefix}Count`] = ages.count
		counts[`{prefix}Overflow`] = ages.overflow
		counts[`{prefix}P50`] = percentile(ages, P50)
		counts[`{prefix}P95`] = percentile(ages, P95)
		counts[`{prefix}P99`] = percentile(ages, P99)
		counts[`{prefix}Max`] = ages.max
	end

	totals(counts, "real", Real)
	totals(counts, "bot", Bot)
	Diagnostics.stop()

	return counts
end

return Diagnostics
