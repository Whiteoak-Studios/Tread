--[[
    ParallelFrames' arm and round, which its lines and arithmetic and the
    runner that hands its rounds to the clones both use
--]]

--!strict
-- One arm of the probe
export type Arm = {
	send: string, -- The frame event the main thread hands each round out at
	wake: string, -- What wakes the workers: a message, the frame event their ConnectParallel callback is on, or none
	spin: number, -- Milliseconds each worker spins a round
}

-- One round as the main thread saw it
export type Round = {
	sent: number, -- os.clock() just before its hand-off
	at: number, -- Where in the arm's log the event it was handed out at stands
	seen: { number }, -- The workers' results readable at each event after the send, the first at at + 1
	starts: { number }, -- Each worker's start by its own os.clock(), read once all were in, empty when never
	finishes: { number },
}

return {}
