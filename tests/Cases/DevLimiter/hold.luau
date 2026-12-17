--[[
    The limiter times each frame from its start to the stamp its Heartbeat
    defers, refusing a start while the last frame is open, and windows
    opened by hand count each frame's figures and the limiter's own time
--]]

--!strict
local Rig = require("../../Fixtures/DevLimiter/Rig")

local MILLISECONDS_PER_SECOND: number = 1000
local MICROSECONDS_PER_SECOND: number = 1e6
local READS_BUSY: number = 3 -- Clock steps in a frame's busy time: its start's own, then two in the Heartbeat handler
local READS_TIMED: number = 2 -- Clock steps in the limiter's own time: one in the stamp, one in the Heartbeat handler
local DRIFT: number = 0.0125 -- Seconds time() runs ahead of the clock by the close
local HAND: string = "Hand"
local LATE: string = "Late"
local LONGEST_MS: number = 150.005 -- The last frame's busy time and deltaTime, past each histogram's top bin
local HAND_HEARTBEATS: number = 8 -- One for each deltaTime in FRAMES
local LATE_HEARTBEATS: number = 2 -- The last two frames'

type Frame = {
	busyMs: number, -- From its start to its stamp, less the clock's own steps
	beforeMs: number, -- Of that, what a Heartbeat handler connected before the limiter's takes
	afterMs: number, -- And what one connected after it takes
	idleMs: number, -- After its stamp and before the next start, which its busy time leaves out
	heartbeatMs: number, -- Stats.HeartbeatTime as its stamp reads it
	spun: boolean?, -- Marked spun before it starts
	twice: boolean?, -- A second PreAnimation before its Heartbeat, which the limiter refuses
	spillMs: number?, -- Of its busy time, what runs after a PreAnimation that comes before its stamp, which is refused
	late: boolean?, -- The late window opens before it
	deltaMs: { number }, -- Each Heartbeat from its start on, the first one closing it
}

-- Each reading sits halfway through a bin, and a frame's clock steps stay under half a bin, so float error and the
-- steps never move a reading into the next one
local FRAMES: { Frame } = {
	{ busyMs = 2.005, beforeMs = 0.5, afterMs = 0.5, idleMs = 10, heartbeatMs = 1.005, deltaMs = { 16.665 } },
	{
		busyMs = 4.005,
		beforeMs = 1,
		afterMs = 1,
		idleMs = 0.5,
		heartbeatMs = 3.005,
		spun = true,
		twice = true,
		deltaMs = { 16.675 },
	},
	-- Its second Heartbeat comes with no start since the first
	{ busyMs = 6.005, beforeMs = 0, afterMs = 2, idleMs = 30, heartbeatMs = 5.005, deltaMs = { 16.685, 16.695 } },
	-- And this one's with only the refused start since
	{
		busyMs = 8.005,
		beforeMs = 1,
		afterMs = 1,
		spillMs = 3,
		idleMs = 2,
		heartbeatMs = 7.005,
		deltaMs = { 16.705, 16.715 },
	},
	{
		busyMs = 20.005,
		beforeMs = 4,
		afterMs = 4,
		idleMs = 1,
		heartbeatMs = 19.005,
		spun = true,
		late = true,
		deltaMs = { 20.005 },
	},
	{ busyMs = LONGEST_MS, beforeMs = 50, afterMs = 50, idleMs = 100, heartbeatMs = 140.005, deltaMs = { LONGEST_MS } },
}

return function (): (boolean, string | nil)
	local rig: Rig.Rig = Rig.new()
	local limiter: any = rig.limiter
	local stepMs: number = rig.step * MILLISECONDS_PER_SECOND

	-- No run is going, so no run window opens
	local function idle(): string?
		return nil
	end

	if limiter.on() then
		return false, "The limiter should be off until it starts"
	end

	rig.start(idle)

	local folder: any = rig.storage:FindFirstChild(rig.config.folder)
	if not limiter.on() or not folder or not folder:IsA("Folder") then
		return false, `Starting should turn the limiter on and make the Folder ServerStorage.{rig.config.folder}`
	end

	local restarted: boolean = pcall(rig.start, idle)
	local preAnimations: number, heartbeats: number = rig.connected()
	if restarted or preAnimations ~= 1 or heartbeats ~= 1 then
		return false,
			`A second start should be refused, leaving 1 start and 1 count connected, not {preAnimations} and {heartbeats}`
	end

	-- What the stand-in Heartbeat handlers on either side of the limiter's take, set frame by frame
	local beforeMs: number = 0
	local afterMs: number = 0

	rig.connect(function ()
		rig.advance(beforeMs)
	end, true)

	rig.connect(function ()
		rig.advance(afterMs)
	end, false)

	local opened: number = rig.now()
	local hand: any = limiter.open(HAND)
	local late: any = nil

	for _, frame: Frame in FRAMES do
		if frame.late then
			late = limiter.open(LATE)
		end

		if frame.spun then
			limiter.mark()
		end

		local spillMs: number = frame.spillMs or 0
		beforeMs = frame.beforeMs
		afterMs = frame.afterMs

		rig.heartbeatTime(frame.heartbeatMs)
		rig.preAnimation()
		rig.advance(frame.busyMs - frame.beforeMs - frame.afterMs - spillMs)

		if frame.twice then
			rig.preAnimation()
		end

		for index: number, deltaMs: number in frame.deltaMs do
			local spills: boolean = index == 1 and frame.spillMs ~= nil
			rig.heartbeat(deltaMs, spills)

			if spills then
				rig.preAnimation()
				rig.advance(spillMs)
				rig.flush()
			end
		end

		rig.advance(frame.idleMs)
	end

	rig.drift(DRIFT)

	local closing: number = rig.now()
	local handSummary: any = limiter.close(hand)
	local lateSummary: any = limiter.close(late)

	local reclosed: boolean = pcall(limiter.close, hand)
	if reclosed then
		return false, "A window should close once"
	end

	if handSummary.name ~= HAND or handSummary.index ~= nil then
		return false,
			`A window opened by hand should keep its name and have no index, not {handSummary.name} and {handSummary.index}`
	end

	local seconds: number = closing - opened
	local ownUs: number = READS_TIMED * rig.step * MICROSECONDS_PER_SECOND

	-- The longest frame's busy time, its clock steps included, read exact as the maximum; each refused start's read
	-- falls inside its frame's busy time too, but stays inside the bin
	local longestMs: number = LONGEST_MS + READS_BUSY * stepMs

	-- Percentiles are worked out over FRAMES with each histogram's 0.01 ms or 0.1 µs bins
	local wrong: string? = Rig.mismatch(handSummary, {
		heartbeats = HAND_HEARTBEATS,
		seconds = seconds,
		rate = HAND_HEARTBEATS / seconds,
		unheld = 2,
		refused = 2,
		timeDriftMs = DRIFT * MILLISECONDS_PER_SECOND,
		busyMs = { p50 = 6.01, p90 = longestMs, p95 = longestMs, p99 = longestMs, max = longestMs, over = 2 },
		fpsP10 = MILLISECONDS_PER_SECOND / longestMs,
		heartbeatTimeMs = {
			spun = { p50 = 3.01, p95 = 19.005, max = 19.005, count = 2 },
			unspun = { p50 = 5.01, p95 = 140.005, max = 140.005, count = 4 },
		},
		deltaMs = { p50 = 16.7, p99 = LONGEST_MS, max = LONGEST_MS },
		limiterUs = { p50 = ownUs, p95 = ownUs, p99 = ownUs, max = ownUs },
		heapKb = { start = 5, finish = 10 }, -- The stand-in heap counts table.create's calls, five histograms a window
		overflow = { busy = 1, spun = 0, unspun = 1, delta = 1, limiter = 0 },
	}, HAND)

	if wrong then
		return false, wrong
	end

	wrong = Rig.mismatch(lateSummary, {
		name = LATE,
		heartbeats = LATE_HEARTBEATS,
		unheld = 0,
		refused = 0,
		busyMs = { p50 = 20.01, max = longestMs, over = 2 },
		heartbeatTimeMs = { spun = { count = 1 }, unspun = { count = 1 } },
		heapKb = { start = 10, finish = 10 },
	}, LATE)

	if wrong then
		return false, wrong
	end

	return true, nil
end
