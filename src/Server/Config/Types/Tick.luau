--[[
    The tick loop's shared types: what a stage runs and when, a ring of its
    times, a stage as the loop keeps it and as start takes it, and the
    per-Heartbeat ring
--]]

--!strict
--!native
-- What a stage runs each tick, handed the tick as the server counts it, unwrapped
export type Run = (tick: number) -> ()

-- Whether a stage given one may run on a tick, the tick as the server counts it
export type Latest = (tick: number) -> boolean

-- What a holding stage leaves to run first each Heartbeat while it holds, true once the hold may end
export type Poll = () -> boolean

-- A ring of times as a stage keeps its runs', each with the tick it ran on, which the finishes are kept in too
export type Ring = {
	times: { number }, -- A ring of seconds, a run's time each, made at its full size
	ticks: { number }, -- The tick each time's run was handed, at the time's own index in a ring of the same size
	beats: { number }, -- The Heartbeat each run came in, by the per-Heartbeat ring's count, at the same index
	held: number, -- The times the ring holds, up to its size, the first that many of times
	head: number, -- The ring index the next time goes at
	last: number, -- The newest time, 0 before the first
}

-- One stage as the loop keeps it, with its times for the last WINDOW_SECONDS
export type Stage = {
	name: string,
	run: Run,
	between: boolean, -- Whether it runs once each Heartbeat, in its first tick or alone when none is due
	latest: Latest?, -- With one, it runs only on the last of a Heartbeat's or a release's ticks this gives true for
	early: Run?, -- With one, a tick that defers runs it in the stage's place and the stage's run at the next Heartbeat
	added: boolean, -- Whether Tick.addStage added it, a game's own stage, whose runs the frame times leave out
	label: string, -- Its profiler label
	times: { number }, -- A ring of seconds, a run's time each, made at its full size
	ticks: { number }, -- The tick each time's run was handed, at the time's own index in a ring of the same size
	beats: { number }, -- The Heartbeat each run came in, by the per-Heartbeat ring's count, at the same index
	held: number, -- The times the ring holds, up to its size, the first that many of times
	head: number, -- The ring index the next time goes at
	last: number, -- The newest time, 0 before the first tick
}

-- The loop's whole work each Heartbeat, by os.clock(): its stages, between stages, polls and releases, in a ring
export type Heartbeats = {
	times: { number }, -- A ring of seconds, one a Heartbeat, made at its full size
	flags: { number }, -- What the loop did in each, at the time's own index: the sum of its flags, TICKED to DEFERRED
	own: { number }, -- Each one's time less the runs of the stages Tick.addStage added, at the time's own index
	deltas: { number }, -- Each one's delta, the seconds since the Heartbeat before, at the time's own index
	held: number, -- The Heartbeats the ring holds, up to its size
	head: number, -- The ring index the next Heartbeat goes at
	count: number, -- The Heartbeats since start, the one running's number while it runs
}

-- A stage as Tick.start is handed one
export type Entry = {
	name: string,
	run: Run,
	between: boolean?, -- Run once each Heartbeat: in its first tick, or with no tick due handed the newest tick run
	latest: Latest?, -- Run at most once a Heartbeat, on the last of its ticks this gives true for
	early: Run?, -- Run in its place by a tick that defers, its run and every later stage's put off to the next Heartbeat
}

return {}
