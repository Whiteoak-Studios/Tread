--[[
    Drive Tread's real tick and relay across simulated Heartbeats, once
    with workers always ready and once with a stall and a delayed round.
--]]

--!strict
local Rig = require("../Fixtures/Server/Rig")
local StandIn = require("../Fixtures/Relay/StandIn")

local POOL: string = "ReplicatedStorage.Packages.Tread.Server.RelayWorkers.Pool"
local BEATS: number = 60
local SECONDS: number = 3
local WORKERS: number = 4
local TIMEOUT: number = 1
local DELAY: number = 8 -- Missed polls in one round, below timeout
local STALL: number = 0.5 -- Extra time charged to one Heartbeat
local OFFSET: number = 0.25 -- Ticks, clear of the next tick's edge
local SPACING: number = 5 -- Studs across the fixture floor
local SEED: number = 1000 -- Epoch of the stand-in clock

export type Counts = { [string]: number }

-- A tick held for workers may resume only after their round is taken or discarded
local function run(simulation: number, relay: number, stalls: boolean): Counts
	local pool: any = nil
	local rig = Rig.new(function (shared: any, settings: any)
		shared.rates = { simulation = simulation, relay = relay }
		settings.relay = { changes = true, workers = WORKERS, timeout = TIMEOUT, split = true }
	end, {
		[POOL] = {
			new = function (count: number, name: string, remote: any, settings: any)
				pool = StandIn.new(count, name, remote, settings)
				return pool
			end,
		},
	})
	local now: number = SEED
	local function clock(): number
		return now
	end
	local scope: any = getfenv(rig.Server.start)
	scope.os = { clock = clock }
	local server: any = rig:start()
	local tread: any = rig.tread
	local stages: any = rig:require(tread.Server.Stages)
	local tick: any = rig:require(tread.Server.Tick.Store)
	local rounds: any = rig:require(tread.Server.Relay.Store)
	local history: any = rig:require(tread.Server.History)
	local owners: any = rig:require(tread.Server.Characters.Owners)
	local handle: any = rig:require(tread.Server.Store)

	local workerCalls: number = 0
	local delivered: number = 0
	local delivery: number = 0
	local delayed: boolean = false
	local timeout: boolean = false
	local frame: number = 0
	local stepBeat: number = 0
	local early: number = 0
	local unfinished: number = 0
	local send: any = pool.send
	local owner: any = owners.send
	local counts: Counts = {
		frames = 0,
		steps = 0,
		skipped = 0,
		dropped = 0,
		split = 0,
		held = 0,
		polls = 0,
		waiting = 0,
		released = 0,
		dispatched = 0,
		finished = 0,
		discarded = 0,
		catchup = 0,
		owner = 0,
		longest = 0,
		maxDebt = 0,
	}
	local stop: () -> () = stages.watchRates()
	server:addStage("check", "decode", function ()
		if rounds.out then
			unfinished += 1
		end
		stepBeat = frame
	end)

	owners.send = function (at: number, setup: any)
		owner(at, setup)
		if stepBeat ~= frame then
			early += 1
		end
		counts.owner += 1
	end
	pool.send = function (self: any, index: number, round: number, shared: buffer, own: buffer)
		workerCalls += 1
		if index == 1 then
			delivery = frame + 1
			if stalls and frame >= BEATS and not delayed then
				delayed = true
				delivery += DELAY
			elseif stalls and frame >= 2 * BEATS and not timeout then
				timeout = true
				delivery += math.ceil(TIMEOUT * BEATS) + 2
			end
		end
		send(self, index, round, shared, own)
	end

	local client: any = rig:require(tread.Network.Client)
	client.Owner.on(function () end)
	client.Relay.on(function () end)
	client.flush()
	rig:deliver()
	server:create(rig.mock.players[1], rig:at(0, 0))
	for i = 2, WORKERS do
		server:create(rig.mock:addBot(`Viewer{i}`), rig:at((i - 1) * SPACING, 0))
	end

	local held: number = 0
	local function beat(dt: number)
		frame += 1
		local previous: number = tick.ran
		if delivery ~= 0 and delivery <= frame then
			pool:deliver()
			delivered += 1
			delivery = 0
		end
		now += dt
		rig.frames:run(dt)
		rig:deliver()
		local flags: number = tick.flags
		held = tick.holding and held + 1 or 0
		counts.longest = math.max(counts.longest, held)
		counts.maxDebt = math.max(counts.maxDebt, math.floor(tick.pending))
		counts.catchup += math.max(tick.ran - previous - 1, 0)
		counts.split += bit32.btest(flags, tick.DEFERRED) and 1 or 0
		counts.held += bit32.btest(flags, tick.HELD) and 1 or 0
		counts.polls += bit32.btest(flags, tick.POLLED) and 1 or 0
		if bit32.btest(flags, tick.RELEASED) then
			counts.released += 1
		elseif bit32.btest(flags, tick.POLLED) then
			counts.waiting += 1
		end
	end
	local frames: number = (SECONDS + (stalls and 1 or 0)) * BEATS
	for i = 1, frames do
		local elapsed: number = 1 / BEATS
		if i == 1 then
			elapsed += OFFSET / simulation
		elseif stalls and i == BEATS // 2 then
			elapsed += STALL
		end
		beat(elapsed)
	end
	counts.frames = frame
	-- Drain the last deferral and poll without adding any more simulated time
	for _ = 1, BEATS do
		if not tick.holding and not tick.deferred and tick.pending < 1 then
			break
		end
		beat(0)
	end
	local result: any = stages.counts()
	counts.steps = tick.ran
	counts.dropped = tick.dropped
	counts.skipped = handle.relaySkipped
	counts.dispatched = result.starts
	counts.finished = result.completed
	counts.discarded = result.dropped
	counts.workerCalls = workerCalls
	counts.deliveries = delivered
	counts.opportunities = result.opportunities
	counts.history = history.bytes()
	counts.unfinished = unfinished
	counts.lateOwner = early
	counts.errors = #rig:reported("stage")
	counts.drain = frame - counts.frames
	counts.unsettled = (tick.holding or tick.deferred or rounds.out) and 1 or 0
	stop()
	return counts
end

return run
