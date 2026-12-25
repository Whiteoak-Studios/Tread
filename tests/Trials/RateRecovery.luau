--[[
    Drive a real Volt endpoint on a controlled clock. A moving target's
    sparse relay crosses wrap then tests the last usable baseline, its
    replacement, and recovery on the following acknowledged record.
--]]

--!strict
local Rig = require("../Fixtures/Server/Rig")
local Environment = require("../Environment")
local Limits = require("@volt/Limits")

local HARNESS: string = "tests/Fixtures/Relay/Harness.luau"
local DEPTH: number = 32
local WRAP: number = 65536
local HEADER: number = 9
local STEP: vector = vector.create(0.25, 0, 0)
local START: vector = vector.create(10, 0, 0)
local COMMANDS: number = 8 -- Maximum debt recovered in a single frame
local DELAY: number = 100 -- Reported render delay in milliseconds
local SECONDS: number = 30
local EPOCH: number = 1000
local REFILL: number = 35
local BURST: number = 60

export type Counts = { [string]: number }

local Recovery = {}

-- A long frame leaves only the debt cap. A network backlog can deliver a longer burst all at once
function Recovery.burst(simulation: number, relay: number): Counts
	local now: number = EPOCH
	local scope: any = getfenv(Limits.admit)
	local before: any = scope.os
	scope.os = {
		clock = function (): number
			return now
		end,
	}
	local ok: boolean, result: any = pcall(function (): Counts
		local rig = Rig.new(function (shared: any)
			shared.rates = { simulation = simulation, relay = relay }
		end)
		rig:start()
		local client: any = rig:require(rig.tread.Network.Client)
		local player: any = rig.mock.players[1]
		local intake: any = rig:require(rig.tread.Network.Server)
		client.flush()
		rig:deliver()

		local function drops(): number
			return #rig:reportedFor("rate", player)
		end

		local sent: number = 0
		local function send(count: number)
			for _ = 1, count do
				sent += 1
				client.Move.fire(sent % WRAP, 0, 0, DELAY, {})
			end
			client.flush()
			rig:deliver()
		end

		local start: number = intake.stats(player).bytesIn
		for i = 1, SECONDS * relay do
			now = EPOCH + i / relay
			send(1)
		end
		local counts: Counts =
			{ normal = drops(), steadyBytes = intake.stats(player).bytesIn - start, normalAttempts = sent }
		now += COMMANDS / simulation
		counts.catchupAttempts = math.ceil(COMMANDS * relay / simulation)
		send(counts.catchupAttempts)
		counts.catchup = drops() - counts.normal
		now += 3
		counts.backlogAttempts = 3 * relay
		local prior: number = drops()
		send(counts.backlogAttempts)
		counts.backlog = drops() - prior
		prior = drops()
		now += 1
		send(REFILL + 1)
		counts.afterSecond = drops() - prior
		prior = drops()
		now += 2
		send(BURST)
		counts.afterTwo = drops() - prior
		counts.packet = #rig:reportedFor("packet", player)
		return counts
	end)
	scope.os = before
	if not ok then
		error(tostring(result))
	end
	return result
end

-- Only a few runs have occurred while the relay tick ages by 31 or 32
function Recovery.expiry(simulation: number, relay: number): Counts
	local Harness: any = Environment.load(HARNESS)
	local harness: any = Harness.new(true, function (shared: any)
		shared.rates = { simulation = simulation, relay = relay }
	end)
	local viewer: any = harness:viewer("Viewer")
	local slot: number = harness:spawn("Player", START)
	local state: any = harness.states[slot]
	harness.tick = WRAP - 2
	harness:run()
	local results: Counts =
		{ baselineBytes = buffer.len(viewer.store[slot]), historyBytes = buffer.len(Harness.Turn.world.history) }
	harness.tick += DEPTH - 2

	local function sample(name: string)
		state.position += STEP
		harness:run()
		local item: any = Harness.find(viewer.seen.changes, slot)
		local decoded: any = Harness.find(viewer.seen.records, slot)
		results[`{name}Age`] = item and item.base or 0
		results[`{name}Size`] = (viewer.seen.sizes[1] or 0) - HEADER
		results[`{name}Error`] = decoded and vector.magnitude(state.position - decoded.position) or -1
	end
	sample("last")
	-- Its newly acknowledged change is now the baseline, so age that one another 32 ticks
	harness.tick += DEPTH - 1
	sample("expired")
	-- Two relay ticks allow the original 20 Hz near tier its next turn even at 30 Hz
	harness.tick += 1
	sample("resumed")
	results.delivered = 0
	results.bytes = 0
	for _ = 1, SECONDS * relay do
		state.position = state.position == START and START + STEP or START
		harness:run()
		if viewer.seen.sizes[1] then
			results.delivered += 1
			results.bytes += viewer.seen.sizes[1]
		end
	end
	return results
end

return Recovery
