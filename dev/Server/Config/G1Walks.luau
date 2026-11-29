--[[
    The G1Walks run's numbers: its seed and walks, where each walk starts
    on the island and how it settles there, the walk program's chances, and
    how long it may hold a Heartbeat and run in all
--]]

--!strict
return {
	seed = 1, -- The draws' seed, so a run's walks are the same on every server
	walks = 10000,
	steps = 20, -- Timed steps in a row, each walk's
	tries = 10, -- Start draws a walk may spend on average, past which the run has found too few starts
	settle = 10, -- Idle steps, untimed, a start may take to come onto the ground

	lift = 0.5, -- Studs above the ground the drop cast found a start's feet are set at, so it settles onto it
	clearance = 10, -- Studs over the island's top the drop cast starts at, and under its bottom it reaches
	sea = 0, -- The sea line's height: ground under it is no start, and feet under it are counted
	sink = 2, -- Studs the first settled start's hull is sunk to ask the exact overlap query whether it sees terrain

	-- Each step's chances: a new heading with sprint drawn again, a crouch toggle, a jump press and an idle step
	chances = { turn = 0.2, sprint = 0.5, crouch = 0.1, jump = 0.05, idle = 0.1 },

	slice = 0.004, -- Seconds of walks between Heartbeat waits, each wait coming before a walk's start
	deadline = 600, -- Seconds the walks may take in all before the run fails

	-- G1's step-time clause in microseconds, printed beside the figures and judged by none of them
	lines = { average = 25, p99 = 60 },
}
