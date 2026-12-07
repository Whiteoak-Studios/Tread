--[[
    The hold lets each frame go a frame after the last release, once a
    Heartbeat, and windows opened by hand count each frame's busy time,
    HeartbeatTime spun or not, deltaTime and the limiter's own time
--]]

--!strict
local Rig = require("../../Fixtures/DevLimiter/Rig")

local MILLISECONDS_PER_SECOND: number = 1000
local MICROSECONDS_PER_SECOND: number = 1e6
local SPIN_READS: number = 4 -- Clock reads a release may land past its due time
local READS_TIMED: number = 2 -- Clock steps in the limiter's own time: one in the hold, one in the Heartbeat before
local DRIFT: number = 0.0125 -- Seconds time() runs ahead of the clock by the close
local HAND: string = "Hand"
local LATE: string = "Late"
local LONGEST_MS: number = 150.005 -- The last frame's busy time and deltaTime, past each histogram's top bin
local HAND_HEARTBEATS: number = 6 -- One for each deltaTime in FRAMES
local LATE_HEARTBEATS: number = 2 -- The last two frames'

type Frame = {
	busyMs: number, -- Since the last release
	heartbeatMs: number, -- Stats.HeartbeatTime as the frame's hold reads it
	spun: boolean?, -- Marked spun before its hold
	twice: boolean?, -- A second PreAnimation before its Heartbeat, which the hold refuses
	late: boolean?, -- The late window opens before it
	deltaMs: { number }, -- Each Heartbeat after its hold
}

-- Each reading sits halfway through a bin, so float error never moves it into the next one
local FRAMES: { Frame } = {
	{ busyMs = 2.005, heartbeatMs = 1.005, deltaMs = { 16.665 } },
	{ busyMs = 4.005, heartbeatMs = 3.005, spun = true, twice = true, deltaMs = { 16.675 } },
	{ busyMs = 6.005, heartbeatMs = 5.005, deltaMs = { 16.685, 16.695 } }, -- Its second Heartbeat comes unheld
	{ busyMs = 20.005, heartbeatMs = 19.005, spun = true, late = true, deltaMs = { 20.005 } },
	{ busyMs = LONGEST_MS, heartbeatMs = 140.005, deltaMs = { LONGEST_MS } },
}

return function (): (boolean, string | nil)
	local rig: Rig.Rig = Rig.new()
	local limiter: any = rig.limiter
	local frameMs: number = rig.config.frameSeconds * MILLISECONDS_PER_SECOND

	local function idle(): string?
		return nil
	end

	if limiter.on() then
		return false, "The hold should be off until it starts"
	end

	rig.start(idle)

	local folder: any = rig.storage:FindFirstChild(rig.config.folder)
	if not limiter.on() or not folder or not folder:IsA("Folder") then
		return false, `Starting should turn the hold on and make the Folder ServerStorage.{rig.config.folder}`
	end

	local restarted: boolean = pcall(rig.start, idle)
	local preAnimations: number, heartbeats: number = rig.connected()
	if restarted or preAnimations ~= 1 or heartbeats ~= 1 then
		return false,
			`A second start should be refused, leaving 1 hold and 1 count connected, not {preAnimations} and {heartbeats}`
	end

	local opened: number = rig.now()
	local hand: any = limiter.open(HAND)
	local late: any = nil

	for index: number, frame: Frame in FRAMES do
		if frame.late then
			late = limiter.open(LATE)
		end

		if frame.spun then
			limiter.mark()
		end

		local from: number = rig.released()
		rig.hold(frame.busyMs, frame.heartbeatMs)

		local dueMs: number = math.max(frame.busyMs, frameMs)
		local due: number = from + dueMs / MILLISECONDS_PER_SECOND
		local released: number = rig.released()
		if released < due or released > due + SPIN_READS * rig.step then
			local afterMs: number = (released - from) * MILLISECONDS_PER_SECOND
			return false, `Frame {index}'s hold let it go {afterMs} ms after the last release, not {dueMs}`
		end

		if frame.twice then
			rig.preAnimation()
		end

		for _, deltaMs: number in frame.deltaMs do
			rig.heartbeat(deltaMs)
		end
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

	-- Percentiles are worked out over FRAMES with each histogram's 0.01 ms or 0.1 µs bins
	local wrong: string? = Rig.mismatch(handSummary, {
		heartbeats = HAND_HEARTBEATS,
		seconds = seconds,
		rate = HAND_HEARTBEATS / seconds,
		unheld = 1,
		refused = 1,
		timeDriftMs = DRIFT * MILLISECONDS_PER_SECOND,
		busyMs = { p50 = 6.01, p90 = LONGEST_MS, p95 = LONGEST_MS, p99 = LONGEST_MS, max = LONGEST_MS, over = 2 },
		fpsP10 = MILLISECONDS_PER_SECOND / LONGEST_MS,
		heartbeatTimeMs = {
			spun = { p50 = 3.01, p95 = 19.005, max = 19.005, count = 2 },
			unspun = { p50 = 5.01, p95 = 140.005, max = 140.005, count = 3 },
		},
		deltaMs = { p50 = 16.69, p99 = LONGEST_MS, max = LONGEST_MS },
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
		busyMs = { p50 = 20.01, max = LONGEST_MS, over = 2 },
		heartbeatTimeMs = { spun = { count = 1 }, unspun = { count = 1 } },
		heapKb = { start = 10, finish = 10 },
	}, LATE)

	if wrong then
		return false, wrong
	end

	return true, nil
end
