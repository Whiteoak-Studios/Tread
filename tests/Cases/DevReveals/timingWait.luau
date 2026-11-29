--[[
    A report whose draw or render time is at or past the ring's newest tick
    waits for a later tick's stamp, and is met with the same figures it would
    have had heard late; one older than the ring counts past it at once
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")

local RADIUS: number = 250 -- Studs, the dev place's antiEsp.nearRadius
local INTERVAL: number = 0.05 -- Seconds a relay tick, at the dev place's 20 a second
local SLOT_IDS: number = 4096 -- A character's id is its slot plus its generation times this
local GENERATION: number = 1
local NEAR: number = 30 -- Studs root to root, inside the radius
local FAR: number = 300 -- And past it
local WINDOW: number = 1
local FIRST: number = 100 -- The tick whose frame's clocks the others count from
local AT: number = 10 -- os.clock at FIRST's PreSimulation
local SHARED: number = 1000 -- GetServerTimeNow then
local SEND: number = 0.018 -- Seconds from each frame's PreSimulation to its first sink, and from a draw to its report
local HEARD: number = 2 * SEND -- Seconds from a draw to its report being heard
local LATER: number = 0.01 -- Seconds past the ring's newest tick the waiting draw of 2) lands at
local RENDER: number = 100.4 -- Each Drawn report's render time, which no Drawn report waits on
local TOLERANCE: number = 1e-6 -- How far a figure may come out from its worked answer, from the clocks' float error
local DRAWN_SLOT: number = 3
local OLD_SLOT: number = 4
local LATE_SLOT: number = 5
local STEADY_SLOT: number = 6

-- One relay tick of every slot driven: whether it was sent, whether the exact test found the target, the reason, the
-- root and the distance root to root
type Tick = { tick: number, sent: boolean, visible: boolean, reason: string, x: number, z: number, distance: number }

-- Visible from 100, cleared and sent at 101, its root at (4, 0) then (14, 5)
local REVEALED: { Tick } = {
	{ tick = 100, sent = false, visible = true, reason = "Hidden", x = 0, z = 0, distance = NEAR },
	{ tick = 101, sent = true, visible = false, reason = "Clear", x = 4, z = 0, distance = NEAR },
}

local LANDED: { Tick } = {
	{ tick = 102, sent = true, visible = false, reason = "Clear", x = 14, z = 5, distance = NEAR },
	{ tick = 103, sent = true, visible = false, reason = "Clear", x = 14, z = 5, distance = NEAR },
}

-- Always sent and still at the origin to 102, then at (10, 0) and past the radius from 103
local STILL: { Tick } = {
	{ tick = 100, sent = true, visible = false, reason = "Clear", x = 0, z = 0, distance = NEAR },
	{ tick = 101, sent = true, visible = false, reason = "Clear", x = 0, z = 0, distance = NEAR },
	{ tick = 102, sent = true, visible = false, reason = "Clear", x = 0, z = 0, distance = NEAR },
}

local MOVED: { Tick } = {
	{ tick = 103, sent = true, visible = false, reason = "Clear", x = 10, z = 0, distance = FAR },
}

local NEXT: { Tick } = {
	{ tick = 104, sent = true, visible = false, reason = "Clear", x = 10, z = 0, distance = FAR },
}

-- The known answers, worked out from the clocks, roots and reports below
local DRAW: number = SHARED + 0.07 -- 0.4 of the way from 101's frame to 102's, when only 101 is stamped
local DRAW_X: number = 8 -- 0.4 of the way from 101's root (4, 0) to 102's (14, 5)
local DRAW_Z: number = 2
local AT_DRAW: number = 5 -- The rig at (5, 6) against (8, 2)

-- Each Steady sample: its draw and render time, its rig, and its figures, near or far, lag ms and two in studs
type Steady = {
	drawn: number,
	render: number,
	x: number,
	z: number,
	near: boolean,
	lag: number,
	fromRender: number,
	atDraw: number,
}

-- Both heard while their pair is near and kept far, by its newest tick when they are met, 103's
local STEADY: { Steady } = {
	-- Drawn 0.4 of the way from 102's frame to 103's, at (4, 0), and rendered between 100 and 101, at 1000.025 and
	-- the origin, so 95 ms behind, 5 studs from the render tick and 3 from the server at the draw
	{ drawn = SHARED + 0.12, render = 100.5, x = 4, z = 3, near = false, lag = 95, fromRender = 5, atDraw = 3 },
	-- Rendered halfway from 102 to 103, at 1000.125 and (5, 0), before 103 is stamped, and drawn 0.8 of the way
	-- from 101's frame to 102's, at the origin, so 35 ms before the render time
	{ drawn = SHARED + 0.09, render = 102.5, x = 8, z = 0, near = false, lag = -35, fromRender = 3, atDraw = 8 },
}

-- A tick's clocks: its frame's PreSimulation INTERVAL a tick on from FIRST's, and its first sink SEND after
local function clocks(tick: number): (number, number, number, number)
	local at: number = AT + (tick - FIRST) * INTERVAL
	local shared: number = SHARED + (tick - FIRST) * INTERVAL

	return at, shared, at + SEND, shared + SEND
end

-- Stamps each tick and times each slot's pair on it, its root kept in the ring as a real player's look keeps it
local function drive(Reveals: any, timing: any, viewing: any, slots: { number }, ticks: { Tick })
	for _, step: Tick in ticks do
		local at: number, shared: number, sentAt: number, sentShared: number = clocks(step.tick)
		local stamp: any = Reveals.stamp(timing, step.tick, at, shared, sentAt, sentShared)

		for _, slot: number in slots do
			local id: number = slot + GENERATION * SLOT_IDS
			stamp.x[id] = step.x
			stamp.z[id] = step.z

			local sent: boolean, visible: boolean, reason: string = step.sent, step.visible, step.reason
			Reveals.timeTick(timing, viewing, stamp, slot, id, sent, visible, reason, step.x, step.z, step.distance)
		end
	end
end

-- A report of a slot, sent SEND after its draw
local function report(kind: string, slot: number, drawn: number, render: number, x: number, z: number): any
	return {
		window = WINDOW,
		kind = kind,
		slot = slot,
		sent = drawn + SEND,
		arrived = kind == "Drawn" and drawn - SEND or 0,
		drawn = drawn,
		waited = kind == "Drawn" and SEND or 0,
		render = render,
		x = x,
		z = z,
	}
end

-- A window's timing and a real player's, holding the always-sent slot
local function window(Reveals: any): (any, any)
	local timing: any = Reveals.timing(RADIUS, INTERVAL, true)
	timing.window = WINDOW

	return timing, Reveals.viewing({ [STEADY_SLOT] = GENERATION })
end

-- Why a figure differs from its worked answer, or nil
local function off(name: string, got: number?, want: number): string?
	if got == nil or math.abs(got - want) > TOLERANCE then
		return `{name} came out {got}, not {want}`
	end

	return nil
end

-- Why a window's samples differ from the worked ones, or nil
local function mismatch(samples: { any }, how: string): string?
	if #samples ~= #STEADY then
		return `{how}, the window kept {#samples} samples, not {#STEADY}`
	end

	for index: number, want: Steady in STEADY do
		local got: any = samples[index]
		local failure: string? = off(`{how}, sample {index}'s lag`, got.lag, want.lag)
			or off(`{how}, sample {index}'s studs from its render tick`, got.fromRender, want.fromRender)
			or off(`{how}, sample {index}'s studs from the server at its draw`, got.atDraw, want.atDraw)
		if failure then
			return failure
		elseif got.near ~= want.near then
			return `{how}, sample {index} read near {got.near}, not {want.near} by its pair's newest tick`
		end
	end

	return nil
end

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local server: any = loaded.game:GetService("ServerScriptService").Server
	local Reveals: any = loaded.require(server.Reveals)
	local ring: number = loaded.require(server.Config.Reveals).timing.ring

	-- 1) A Drawn report heard before the tick after its draw is stamped waits, and once that tick's roots are in it
	-- gets the server's root lerped between the two ticks at the draw
	local timing: any, viewing: any = window(Reveals)
	drive(Reveals, timing, viewing, { DRAWN_SLOT }, REVEALED)
	local reveal: any = timing.reveals[1]
	Reveals.heard(timing, viewing, report("Drawn", DRAWN_SLOT, DRAW, RENDER, 5, 6), DRAW + HEARD, nil)
	if reveal.report ~= "Drawn" or reveal.drawX ~= nil or timing.past ~= 0 or #timing.waiting ~= 1 then
		local counts: string = `{timing.past} past the ring and {#timing.waiting} waiting`
		return false, `A draw after the newest tick read {reveal.report} at {reveal.drawX}, with {counts}`
	end

	drive(Reveals, timing, viewing, { DRAWN_SLOT }, LANDED)
	local failure: string? = off("The server's root across at the draw", reveal.drawX, DRAW_X)
		or off("The server's root along at the draw", reveal.drawZ, DRAW_Z)
		or off("The rig against the server's root at the draw", Reveals.legs(reveal, INTERVAL).atDraw, AT_DRAW)
	if failure then
		return false, failure
	elseif timing.past ~= 0 or #timing.waiting ~= 0 then
		return false, `Met once its tick landed, the draw left {timing.past} past and {#timing.waiting} waiting`
	end

	-- 2) A draw older than the ring's oldest tick counts past it at once, and one after its newest still waiting
	-- when the window closes is counted past it on the line
	local closing: any, closingViewing: any = window(Reveals)
	drive(Reveals, closing, closingViewing, { OLD_SLOT, LATE_SLOT }, REVEALED)
	-- A full ring's ticks after the reveal's, so the ring no longer holds the reveal's or the one before it
	local revealedOn: number = REVEALED[#REVEALED].tick
	local filler: { Tick } = {}
	for tick: number = revealedOn + 1, revealedOn + ring do
		local step: Tick =
			{ tick = tick, sent = true, visible = false, reason = "Clear", x = 0, z = 0, distance = NEAR }
		table.insert(filler, step)
	end

	drive(Reveals, closing, closingViewing, { OLD_SLOT, LATE_SLOT }, filler)
	Reveals.heard(closing, closingViewing, report("Drawn", OLD_SLOT, DRAW, RENDER, 5, 6), DRAW + HEARD, nil)
	if closing.past ~= 1 or #closing.waiting ~= 0 then
		return false, `A draw older than the ring counted {closing.past} past it, with {#closing.waiting} waiting`
	end

	local _, newest: number = clocks(revealedOn + ring)
	local late: any = report("Drawn", LATE_SLOT, newest + LATER, RENDER, 5, 6)
	Reveals.heard(closing, closingViewing, late, newest + LATER + HEARD, nil)
	local line: string = Reveals.timingLine(closing)
	if closing.past ~= 1 or #closing.waiting ~= 1 then
		return false, `A draw after the newest tick counted {closing.past} past, with {#closing.waiting} waiting`
	elseif not string.find(line, ", 2 past the ring;", 1, true) then
		return false, `With one past the ring and one waiting the line read "{line}", not counting 2 past the ring`
	end

	-- 3) Steady samples heard before the tick after their draw or render time is stamped wait, and are kept once its
	-- roots are in with the figures the same reports heard after it give
	local early: any, earlyViewing: any = window(Reveals)
	local heardLate: any, lateViewing: any = window(Reveals)
	drive(Reveals, early, earlyViewing, { STEADY_SLOT }, STILL)
	drive(Reveals, heardLate, lateViewing, { STEADY_SLOT }, STILL)
	drive(Reveals, heardLate, lateViewing, { STEADY_SLOT }, MOVED)

	for _, steady: Steady in STEADY do
		local sampled: any = report("Steady", STEADY_SLOT, steady.drawn, steady.render, steady.x, steady.z)
		Reveals.heard(early, earlyViewing, sampled, steady.drawn + HEARD, "Clear")
		Reveals.heard(heardLate, lateViewing, sampled, steady.drawn + HEARD, "Clear")
	end

	if #early.samples ~= 0 or #early.waiting ~= #STEADY or early.past ~= 0 then
		local counts: string = `{#early.samples} samples, {early.past} past the ring and {#early.waiting} waiting`
		return false, `Heard before the tick after each, the samples left {counts}`
	end

	drive(Reveals, early, earlyViewing, { STEADY_SLOT }, MOVED)
	drive(Reveals, early, earlyViewing, { STEADY_SLOT }, NEXT)
	local earlyLine: string = Reveals.timingLine(early)
	local lateLine: string = Reveals.timingLine(heardLate)
	failure = mismatch(heardLate.samples, "Heard late") or mismatch(early.samples, "Heard early")
	if failure then
		return false, failure
	elseif early.past ~= 0 or #early.waiting ~= 0 then
		return false, `Met once the tick landed, the samples left {early.past} past and {#early.waiting} waiting`
	elseif earlyLine ~= lateLine then
		return false, `Heard early the line read "{earlyLine}", and heard late "{lateLine}"`
	end

	return true, nil
end
