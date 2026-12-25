--[[
    The bot harness pools Tread's time a Heartbeat less the bots' stage over
    every Heartbeat a deferring load's window took, those before its first
    tick too, by nearest rank, with the ticks the split deferred
--]]

--!strict
local Window = require("../../Fixtures/DevStep/Window")

local LABEL: string = "Bots S4 seed 1"
local COUNT: number = 20 -- Heartbeats the ring holds, all of them taken, Heartbeat b's time b ms
local BOTS_BEAT: number = 20 -- The one Heartbeat the bots' stage ran in, a deferred tick's finish
local BOTS_TIME: number = 0.0195 -- Seconds it took there
local MILLISECONDS: number = 1000 -- A second's
local CLOSE: number = 1e-9 -- Milliseconds two times may differ by in floating point and still match

-- Two Heartbeats before the first tick, then six deferred ticks, each its tick alone, its rest dispatching and held,
-- and the poll releasing it: Tick's flags, ticked 1, held 2, polled 4, released 8 and deferred 16
local BEFORE: { number } = { 0, 0 }
local DEFERRING: { number } = { 1, 18, 12 }
local TICKS: number = 6

-- The pooled line's head, before its figures
local POOLED: string = `{LABEL} Tread ms a Heartbeat over every Heartbeat, less the bots' stage, p50/p95/p99`

-- Worked by hand by nearest rank: less the bots' stage the Heartbeats read 1 to 19 ms and 0.5, so of the 20, p50 is
-- the 10th smallest, 9, p95 the 19th, 18, and p99 the 20th, 19
local HEAD: string = `{POOLED} 9.000/18.000/19.000 over 20 Heartbeats; 6 ticks deferred, 0 fallbacks`
local LINE: string = `{HEAD}; mean/max ms 9.525/19.000, 3 past 1/60 s, longest 3`
local POOLED_LINE: number = 3 -- Its place among the window's lines, after the line by place

return function (): (boolean, string | nil)
	local Run: any = Window.run()

	local flags: { number } = table.clone(BEFORE)
	for _ = 1, TICKS do
		table.move(DEFERRING, 1, #DEFERRING, #flags + 1, flags)
	end

	-- Heartbeat b at ring index b, the ring wrapped back to its first slot for the next
	local beats: any = { times = table.create(COUNT, 0), flags = flags, held = COUNT, head = 0, count = COUNT }
	for beat: number = 1, COUNT do
		beats.times[beat] = beat / MILLISECONDS
	end

	-- The bots' stage's ring, holding its one run, the deferred last tick's, with the Heartbeat it came in
	local bots: any = {
		name = "bots",
		times = { BOTS_TIME },
		ticks = { TICKS },
		beats = { BOTS_BEAT },
		held = 1,
		head = 0,
	}
	local taken: any = Window.taken()
	taken.readout = { times = {}, flags = {}, bots = {}, through = 0, lost = 0 }
	Run.takeBeats(taken.readout, beats, bots)

	-- 1) Each Heartbeat's own time less the bots' stage, oldest first, the bots' stage taken where it ran
	local pooled: { number } = Run.pooled(taken.readout)
	if #pooled ~= COUNT then
		return false, `The readout pooled {#pooled} Heartbeats, not {COUNT}`
	end

	for beat: number, time: number in pooled do
		local due: number = beat
		if beat == BOTS_BEAT then
			due = beat - BOTS_TIME * MILLISECONDS
		end

		if math.abs(time - due) > CLOSE then
			return false, `Heartbeat {beat} pooled at {time} ms, not {due}`
		end
	end

	-- 2) The line, after the line by place, at p50, p95 and p99 with the deferred ticks and no fallback
	local line: string? = Run.lines(LABEL, taken)[POOLED_LINE]
	if line ~= LINE then
		return false, `The pooled line read:\n{line}\nnot:\n{LINE}`
	end

	return true, nil
end
