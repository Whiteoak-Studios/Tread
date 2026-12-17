--[[
    The server's own tick stages, the tick started on them, and what the
    relay stage keeps from one run to its next: the relay ticks it ran and
    sent the owners of, its first failure and the send's time
--]]

--!strict
local Stages = {}

local AntiEsp = require(script.Parent.AntiEsp)
local Characters = require(script.Parent.Characters)
local Config = require(script.Parent.Parent.Config)
local History = require(script.Parent.History)
local Relay = require(script.Parent.Relay)
local ServerTypes = require(script.Parent.Config.Types.Server)
local Steps = require(script.Parent.Characters.Steps)
local Store = require(script.Parent.Store)
local Taps = require(script.Parent.Taps)
local Tick = require(script.Parent.Tick)

type Network = ServerTypes.Network
type ServerSettings = Config.ServerSettings
type Shared = Config.Shared

local SimulationRate: number = 0 -- From the shared table at start, Hz
local RelayRate: number = 0

local Relayed: number = 0 -- The relay tick the relay last ran, unwrapped, 0 before the first
local Owned: number = 0 -- The relay tick the relay stage's early part last sent the OwnerStates of, 0 before the first

-- The send's time, which Store.send holds: when the newest tick's decode began, by the handle's clock, when that of
-- the tick whose blocks are out did, and the relay tick of the last
local DecodedAt: number = 0
local SendFrom: number = 0
local SendAt: number = 0
local SendOut: boolean = false -- Whether that last was at a finish, the blocks of a round out on the workers
local Smoothing: number = 0 -- The server settings' rewind.rttSmoothing, the seconds the send's time is smoothed over

local DispatchedAt: number = 0 -- When the round out was sent, by the handle's clock

-- What the relay's own work first threw since its stage or its finish began, raised again once the flush has gone
local RelayFailure: string = ""

-- Keeps where the relay's first error was raised, with its stack, for the relay stage to raise after its flush
local function keepFailure(message: any)
	if RelayFailure == "" then
		RelayFailure = debug.traceback(tostring(message), 2)
	end
end

--[[
    Takes the seconds from the decode of the tick whose blocks just went
    out to now into the send's time, smoothed as a connection's round trip
    is, each measure weighed by the relay ticks since the last, with
    whether they went at a finish, after a round out on the workers
--]]

local function measureSend(out: boolean)
	local seconds: number = Store.clock() - SendFrom
	if SendAt == 0 then
		Store.send = seconds
	else
		local weight: number = 1 - math.exp(-(Relayed - SendAt) / RelayRate / Smoothing)
		Store.send += weight * (seconds - Store.send)
	end

	SendAt = Relayed
	SendOut = out
end

-- The relay tick a simulation tick starts, nil for one that starts none, as at a 60 Hz simulation with a 30 Hz relay
local function relayTickOf(tick: number): number?
	local relayTick: number = math.floor(tick * RelayRate / SimulationRate)
	if relayTick == math.floor((tick - 1) * RelayRate / SimulationRate) then
		return nil
	end

	return relayTick
end

-- Whether a simulation tick starts a relay tick, the ticks the relay stage may run on
local function startsRelayTick(tick: number): boolean
	return relayTickOf(tick) ~= nil
end

--[[
    Starts the tick on Heartbeat at the simulation rate on the server's own
    stages, decode, simulate, npcs, history, antiEsp and relay, in that
    order, with the split by stage as relay.split gives it
--]]

function Stages.start(network: Network, shared: Shared, server: ServerSettings)
	SimulationRate = shared.rates.simulation
	RelayRate = shared.rates.relay
	Smoothing = server.rewind.rttSmoothing

	local relay: typeof(server.relay) = server.relay
	local slice: number = server.antiEsp.slice

	-- Flushes Tread's sends, timed as the relay's clock section named while relay.clocks is on
	local function flush(section: string)
		if not Store.relayClocks then
			network.flush()

			return
		end

		local began: number = Store.clock()
		network.flush()
		Relay.clocked(section, Store.clock() - began)
	end

	-- The held relay tick's poll, false while its round is out and inside the timeout, then its sends, anti-ESP's held
	-- changes, the flush and the taps' frame, raising what the finish or the drop threw once the flush has gone
	local function finishRelay(): boolean
		RelayFailure = ""

		local dropped: boolean = false
		local landed: boolean, finished: boolean? = xpcall(Relay.finish, keepFailure)
		if landed and not finished then
			if Store.clock() - DispatchedAt < Store.relayTimeout then
				return false
			end

			Store.relayDropped += 1
			dropped = true
			landed = xpcall(Relay.drop, keepFailure)
		end

		-- After the round's asks, as each change held since the dispatch would have come after the run's
		local released: boolean = xpcall(AntiEsp.release, keepFailure)

		-- None wait unless the relay stage threw before firing its acknowledgments, which then leave as they would have
		local acked: boolean = xpcall(Characters.acks, keepFailure)
		flush("flushFinish")

		-- A round given up sent none of its workers' blocks, so it gives the send's time nothing
		if not dropped then
			measureSend(true)
		end

		if Taps.observing then
			Taps.finish(Relayed)
		end

		if not (landed and released and acked) then
			error(RelayFailure, 0)
		end

		return true
	end

	Tick.start(shared.rates.simulation, server.catchUp, {
		{
			-- The history's send lag is the send's time while the split is on and the newest blocks went at a finish,
			-- without which no tick defers, and 0 otherwise, from the first tick that finds it off. It is set after the
			-- decode, so a refusal costs the tick nothing, and before any later stage reads the history's lag
			name = "decode",
			run = function (tick: number)
				DecodedAt = Store.clock()
				Steps.decode(tick)
				History.sendLag(Tick.splitOn() and SendOut and Store.send or 0)
			end,
		},
		{ name = "simulate", run = Steps.simulate },
		{ name = "npcs", run = Steps.npcs },
		{
			name = "history",
			run = function (tick: number)
				local relayTick: number? = relayTickOf(tick)
				if relayTick then
					Characters.history(tick, relayTick)
				end
			end,
		},
		{
			name = "antiEsp",
			between = true,
			run = function (_: number)
				AntiEsp.run(slice, Store.clock())
			end,
		},
		{
			-- At most once a Heartbeat, on the last of its ticks that starts a relay tick. A tick the split defers runs
			-- only the early part on its own Heartbeat, and the run on the next
			name = "relay",
			latest = startsRelayTick,

			-- Every OwnerState and feed sent with a flush of its own, its acknowledgments left queued for the run to
			-- fire after the dispatch's flush, and Relayed left alone, so a run a later tick skips still counts
			early = function (tick: number)
				local relayTick: number? = relayTickOf(tick)
				if not relayTick then
					return
				end

				Owned = relayTick
				RelayFailure = ""

				local sent: boolean = xpcall(Characters.sendOwners, keepFailure, relayTick)
				network.flush()

				if not sent then
					error(RelayFailure, 0)
				end
			end,

			run = function (tick: number)
				local relayTick: number? = relayTickOf(tick)
				if not relayTick then
					return
				end

				-- The early part sent OwnerStates for a tick whose run this one skipped, which no frame carries
				if Owned > Relayed and Owned < relayTick and Taps.observing then
					Taps.dropOwners()
				end

				Store.relaySkipped += relayTick - Relayed - 1
				Relayed = relayTick
				RelayFailure = ""
				SendFrom = DecodedAt

				local ran: boolean = xpcall(Characters.relay, keepFailure, relayTick, tick)
				local landed: boolean, finished: boolean? = xpcall(Relay.finish, keepFailure)

				-- A round out on the workers holds the tick for its finish, with anti-ESP held before anything the
				-- flush calls can change it, while every full OwnerState and in-process block still goes now. Its
				-- acknowledgments are fired after the flush, so they wait in each player's batch and leave with
				-- the player's blocks at the finish's
				if landed and not finished then
					Tick.hold(finishRelay)
					AntiEsp.hold()
					DispatchedAt = Store.clock()
					flush("flushTick")

					local acked: boolean = xpcall(Characters.acks, keepFailure)
					if not (ran and acked) then
						error(RelayFailure, 0)
					end

					return
				end

				local acked: boolean = xpcall(Characters.acks, keepFailure)
				flush("flushTick")
				measureSend(false)

				-- After the flush, so a sink's work never holds back what the relay sent
				if Taps.observing then
					Taps.finish(relayTick)
				end

				if not (ran and landed and acked) then
					error(RelayFailure, 0)
				end
			end,
		},
	})

	-- Engages only once the relay stage holds its tick for a round out on the workers, so it does nothing without one
	Tick.useSplit(relay ~= nil and relay.split == true)
end

return Stages
