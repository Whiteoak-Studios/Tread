--[[
    The server handle's shared state, each a field its files read and write
    here: who has joined, the gravity a call set, the counters a stats read
    takes the change of, the relay's settings and figures, and the clock
--]]

--!strict
local ServerTypes = require(script.Parent.Config.Types.Server)

local TICK_WRAP: number = 2 ^ 32 -- The Shared message carries the server's tick in a u32

type Key = ServerTypes.Key

local Store = {
	TICK_WRAP = TICK_WRAP,

	joined = {} :: { Key }, -- Every player and bot Volt has set up on Tread's scope, which the slot table goes to

	-- The gravity the latest setGravity call set, studs/s², and the simulation tick it applies from, unwrapped; nil
	-- until a call, while the shared table's step.gravity holds
	gravity = nil :: number?,
	gravityTick = nil :: number?,

	-- The server's counters, each added to where its event is seen, which a stats read gives the change of since the
	-- last
	standIns = 0,
	late = 0,
	bytesOut = 0, -- The bytes of every buffer the server's own sends handed Volt
	readBlock = nil :: ((keys: { Key }, data: buffer, withheld: boolean) -> ())?, -- A dev window's block counts
	reportCounts = {} :: { [string]: number }, -- Every report by kind
	relaySkipped = 0, -- The relay ticks the relay didn't run, each counted at the next run
	relayDropped = 0, -- The workers' rounds given up past relay.timeout

	-- The seconds from the decode of the tick whose blocks are out to the flush that sent them, smoothed, 0 before
	-- the first
	send = 0,

	-- Seconds a round out on the workers may take before it is given up, from relay.timeout, 0 while they are off
	relayTimeout = 0,
	relayClocks = false, -- Whether relay.clocks is on, so the relay's flushes are timed for its clocks

	-- The clock every file of the handle times by, which start sets to one read through the handle's own os
	clock = os.clock,
}

return Store
