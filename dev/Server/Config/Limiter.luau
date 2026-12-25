--[[
    The dev server's frame limiter: the frame its busy time is read against,
    the folder its run windows are published in, and each histogram's bins
--]]

--!strict
return {
	frameSeconds = 1 / 60, -- The frame a busy time past it counts as over, a 60 Hz server's
	folder = "LimiterWindows", -- ServerStorage's folder each run window is published in, which never replicates

	busy = { width = 0.01, bins = 10000 }, -- A frame's busy time, in ms, to 100 ms
	heartbeatTime = { width = 0.01, bins = 10000 }, -- Stats.HeartbeatTime, in ms, to 100 ms
	delta = { width = 0.01, bins = 10000 }, -- Heartbeat's deltaTime, in ms, to 100 ms
	limiter = { width = 0.1, bins = 10000 }, -- The limiter's own time a frame, in µs, to 1,000 µs
}
