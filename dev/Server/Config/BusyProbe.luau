--[[
    The busy probe's numbers: its wait for a player and its settle, its
    windows and the gap between them, its folder, its histograms' bins and
    its Heartbeat spin
--]]

--!strict
return {
	join = 120, -- Seconds the probe waits for a player to join before it fails
	poll = 1, -- Seconds between its looks for one
	settle = 30, -- Seconds from the join to the first window
	window = 60, -- Seconds each window reads
	gap = 5, -- Seconds from one window's close to the next one's open
	windows = 3, -- Windows read
	folder = "BusyProbe", -- ServerStorage's folder each window is published in, which never replicates
	bins = { width = 0.01, bins = 10000 }, -- Each gap's, the sum's, the frame's and deltaTime's, in ms, to 100 ms
	binsApart = 1, -- How many bins the probe's busy p50 may read from the limiter's, with the limiter on
	pairSpinMs = 1, -- Milliseconds the later of the probe's two Heartbeat handlers spins each frame
}
