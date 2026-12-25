--[[
    The Hold scenario's numbers: its wait for a player and its settle, its
    eight windows in order with each one's spin, and the lines its checks
    judge the hold by
--]]

--!strict
return {
	join = 120, -- Seconds the scenario waits for a player to join before it fails
	poll = 1, -- Seconds between its looks for one
	settle = 60, -- Seconds from the join to the first window
	window = 60, -- Seconds each window reads
	gap = 5, -- Seconds from one window's close to the next one's open
	gaps = 4, -- Gaps between ticks counted size by size, in Heartbeats from 1, with every longer one counted together

	-- Each window in the order it runs: a plain one spins nothing, a spin one spins its spinMs every Heartbeat, and
	-- the mixed one spins its spinMs every Heartbeat with mixed's extra on top
	windows = {
		{ kind = "plain", spinMs = 0 },
		{ kind = "spin", spinMs = 2 },
		{ kind = "spin", spinMs = 5 },
		{ kind = "plain", spinMs = 0 },
		{ kind = "spin", spinMs = 10 },
		{ kind = "spin", spinMs = 14 },
		{ kind = "mixed", spinMs = 0.5 },
		{ kind = "plain", spinMs = 0 },
	},

	mixed = {
		extraMs = 5, -- What the mixed window spins on top every so many Heartbeats, each such frame marked spun
		every = 8, -- How many Heartbeats apart those frames are
	},

	checks = {
		rate = 60, -- Heartbeats a second each plain window holds, by os.clock()
		rateTolerance = 0.1, -- How far from it a plain window's rate may read
		unheld = 3, -- The most Heartbeats with no frame started since the one before a plain window may have
		refused = 3, -- The most frame starts a plain window may refuse, each a PreAnimation before the last stamp ran
		spinToleranceMs = 0.1, -- How far a spin window's busy p50 may read from the plain windows' mean plus its spin
		tickRate = 20, -- Tread's ticks a second in each plain window, timed from its first tick to its last
		tickTolerance = 0.05, -- How far from it a plain window's tick rate may read
		limiterUs = 20, -- What every window's limiter time at p95 stays under, in µs
	},
}
