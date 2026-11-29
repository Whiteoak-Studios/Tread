--[[
    A timed reveal's legs come from the clocks its ticks were stamped with
    and its report: the server's legs on os.clock, its trip on the shared
    clock, its on-screen lateness across the wrap and its rig in studs
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")

local RADIUS: number = 250 -- Studs, the dev place's antiEsp.nearRadius
local INTERVAL: number = 0.05 -- Seconds a relay tick, at the dev place's 20 a second
local SLOT_IDS: number = 4096 -- A character's id is its slot plus its generation times this
local GENERATION: number = 1
local DISTANCE: number = 30 -- Studs root to root, near
local WINDOW: number = 1
local FIRST: number = 100 -- The tick whose frame's clocks the others count from
local AT: number = 10 -- os.clock at FIRST's PreSimulation
local SHARED: number = 1000 -- GetServerTimeNow then
local SEND: number = 0.018 -- Seconds from each frame's PreSimulation to its first sink
local AWAY: number = 10 -- Seconds past the ring's newest tick a draw lands at
local TOLERANCE: number = 1e-6 -- How far a figure may come out from its worked answer, from the clocks' float error
local MILLISECONDS: number = 1000
local TIMED_SLOT: number = 3
local WRAPPED_SLOT: number = 4

-- The timed reveal's report, on the client's server clock: its arrival, its draw and its render time in relay ticks
local ARRIVAL: number = SHARED + 0.160
local DRAW: number = SHARED + 0.176
local RENDER: number = 99.4
local WRAPPED_RENDER: number = 63.4 -- The wrapped reveal's, 0.6 of a tick before 65,600's low 16 bits, 64

-- One relay tick of the pair: whether it was sent, whether the exact test found the target, the reason, the root
type Tick = { tick: number, sent: boolean, visible: boolean, reason: string, x: number, z: number }

-- Visible from 100, cleared and sent at 102, then moving on to (6, 8) and (6, 12) as the client draws it
local TIMED: { Tick } = {
	{ tick = 99, sent = false, visible = false, reason = "Hidden", x = 0, z = 0 },
	{ tick = 100, sent = false, visible = true, reason = "Hidden", x = 0, z = 0 },
	{ tick = 101, sent = false, visible = true, reason = "Hidden", x = 2, z = 0 },
	{ tick = 102, sent = true, visible = false, reason = "Clear", x = 4, z = 4 },
	{ tick = 103, sent = true, visible = false, reason = "Clear", x = 6, z = 8 },
	{ tick = 104, sent = true, visible = false, reason = "Clear", x = 6, z = 12 },
}

-- Visible from 65,600, past the wrap of the 16 bits a block's tick carries, and sent at 65,601
local WRAPPED: { Tick } = {
	{ tick = 65599, sent = false, visible = false, reason = "Hidden", x = 0, z = 0 },
	{ tick = 65600, sent = false, visible = true, reason = "Hidden", x = 0, z = 0 },
	{ tick = 65601, sent = true, visible = false, reason = "Clear", x = 0, z = 0 },
}

-- The known answer, worked out from the clocks and roots above and the reports below
local VERDICT: number = 100 -- A(C) 10.100 against A(V) 10.000
local SENT: number = 18 -- F(R) 10.118 against A(C)
local TRIP: number = 42 -- The arrival at 1000.160 against F_G(R) 1000.118
local WAITED: number = 16
local TOTAL: number = 176 -- The draw at 1000.176 against A_G(V) 1000.000
local LATE: number = -30 -- Render time 99.4 against tick 100, a relay tick 50 ms
local FROM_SEEN: number = 5 -- The rig at (3, 4) against the root at (0, 0) when seen
local AT_DRAW: number = math.sqrt(3 ^ 2 + 6.08 ^ 2) -- Against (6, 10.08), 0.52 of the way from 103's root to 104's

-- A tick's clocks: its frame's PreSimulation INTERVAL a tick on from FIRST's, and its first sink SEND after
local function clocks(tick: number): (number, number, number, number)
	local at: number = AT + (tick - FIRST) * INTERVAL
	local shared: number = SHARED + (tick - FIRST) * INTERVAL

	return at, shared, at + SEND, shared + SEND
end

-- Stamps and times each tick of one slot's pair, its root kept in the ring as a real player's look keeps it
local function drive(Reveals: any, timing: any, viewing: any, slot: number, ticks: { Tick })
	local id: number = slot + GENERATION * SLOT_IDS
	for _, step: Tick in ticks do
		local at: number, shared: number, sentAt: number, sentShared: number = clocks(step.tick)
		local stamp: any = Reveals.stamp(timing, step.tick, at, shared, sentAt, sentShared)
		stamp.x[id] = step.x
		stamp.z[id] = step.z

		Reveals.timeTick(
			timing,
			viewing,
			stamp,
			slot,
			id,
			step.sent,
			step.visible,
			step.reason,
			step.x,
			step.z,
			DISTANCE
		)
	end
end

-- A Drawn report of a slot, sent a moment after its draw
local function drawn(slot: number, arrived: number, at: number, render: number, x: number, z: number): any
	return {
		window = WINDOW,
		kind = "Drawn",
		slot = slot,
		sent = at + SEND,
		arrived = arrived,
		drawn = at,
		waited = WAITED / MILLISECONDS,
		render = render,
		x = x,
		z = z,
	}
end

-- Why a figure differs from its worked answer, or nil
local function off(name: string, got: number?, want: number): string?
	if got == nil or math.abs(got - want) > TOLERANCE then
		return `{name} came out {got}, not {want}`
	end

	return nil
end

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local Reveals: any = loaded.require(loaded.game:GetService("ServerScriptService").Server.Reveals)

	local timing: any = Reveals.timing(RADIUS, INTERVAL, true)
	timing.window = WINDOW
	local viewing: any = Reveals.viewing({})

	-- 1) Seen at 100, cleared and sent at 102, drawn at 1000.176 at render 99.4
	drive(Reveals, timing, viewing, TIMED_SLOT, TIMED)
	local first: any = timing.reveals[1]
	if #timing.reveals ~= 1 or first.seen ~= 100 or first.cleared ~= 102 or first.tick ~= 102 then
		return false, `The pair gave {#timing.reveals} reveals, not one seen at 100, cleared and sent at 102`
	end

	Reveals.heard(timing, viewing, drawn(TIMED_SLOT, ARRIVAL, DRAW, RENDER, 3, 4), DRAW + SEND, nil)

	local legs: any = Reveals.legs(first, INTERVAL)
	local failure: string? = off("Seen to verdict", legs.verdict, VERDICT)
		or off("Verdict to send", legs.send, SENT)
		or off("Send to arrival", legs.arrival, TRIP)
		or off("Arrival to draw", legs.draw, WAITED)
		or off("Seen to draw", legs.total, TOTAL)
		or off("On-screen late", legs.late, LATE)
		or off("Studs from seen", legs.fromSeen, FROM_SEEN)
		or off("Studs from the server at the draw", legs.atDraw, AT_DRAW)
	if failure then
		return false, failure
	elseif timing.past ~= 0 then
		return false, `A draw inside the ring counted {timing.past} past it`
	end

	-- 2) Seen at 65,600 and drawn at render 63.4, its whole tick 64 by the low 16 bits: 30 ms early, and its draw
	-- after the ring's newest tick waiting for a later tick, which the line counts past the ring while it waits
	drive(Reveals, timing, viewing, WRAPPED_SLOT, WRAPPED)
	local wrapped: any = timing.reveals[2]
	local _, newest: number = clocks(65601)
	local report: any = drawn(WRAPPED_SLOT, newest, newest + AWAY, WRAPPED_RENDER, 0, 0)
	Reveals.heard(timing, viewing, report, newest + AWAY + SEND, nil)

	local wrappedLegs: any = Reveals.legs(wrapped, INTERVAL)
	local line: string = Reveals.timingLine(timing)
	failure = off("Across the wrap, on-screen late", wrappedLegs.late, LATE)
	if failure then
		return false, failure
	elseif wrapped.seen ~= 65600 then
		return false, `The reveal across the wrap was seen at {wrapped.seen}, not 65600`
	elseif timing.past ~= 0 or #timing.waiting ~= 1 or wrappedLegs.atDraw ~= nil then
		local counts: string = `{timing.past} past the ring and {#timing.waiting} waiting`
		return false, `A draw after the ring's newest tick counted {counts}, giving {wrappedLegs.atDraw} studs`
	elseif not string.find(line, ", 1 past the ring;", 1, true) then
		return false, `With one draw waiting the line read "{line}", which does not count it past the ring`
	end

	return true, nil
end
