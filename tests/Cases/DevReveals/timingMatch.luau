--[[
    A real player's reports meet the reveals waiting on their slots: the
    newest of a slot takes its report, another window's is dropped, and a
    Teammate's sample is left out, with the clock offset bracketed by both
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")

local RADIUS: number = 250 -- Studs, the dev place's antiEsp.nearRadius
local INTERVAL: number = 0.05 -- Seconds a relay tick, at the dev place's 20 a second
local SLOT_IDS: number = 4096 -- A character's id is its slot plus its generation times this
local GENERATION: number = 1
local DISTANCE: number = 30 -- Studs root to root, near
local WINDOW: number = 1
local AT: number = 10 -- os.clock at tick 0's PreSimulation
local SHARED: number = 1000 -- GetServerTimeNow then
local SEND: number = 0.02 -- Seconds from each frame's PreSimulation to its first sink
local TICKS: number = 6

-- The enemies revealed at tick 2, one of them hidden at 3 and revealed again at 4, and an enemy always sent
local DRAWN: number = 1
local IGNORED: number = 2 -- Its one report carries another window's number
local AGAIN: number = 3
local UNDRAWN: number = 4
local STEADY: number = 5

-- The known answer, worked out from the reports below: the offset at least the 0.01 s r3's send ran ahead of its
-- arrival and at most r1's 0.04 s trip, over the five reports of this window and the three that met a reveal
local GROUP: string = "near 5 (Clear 5): 2 timed, 0 never seen, 1 undrawn, 2 unreported: "
local SAMPLED: string =
	"always sent near 1: ms lag 45/45/45, studs from render tick 0.0/0.0/0.0, from server at draw 0.9/0.9/0.9"
local OFFSET: string = "clock offset ms 10 to 40 from 5 up and 3 down"

-- One report as the listener hears it, and the server's clock as it does
type Heard = { report: { [string]: any }, received: number, reason: string? }

-- A client's report of a slot as the listener decodes it, its wait 0 and its rig on the X axis
local function report(
	window: number,
	kind: string,
	slot: number,
	sent: number,
	arrived: number,
	drawn: number,
	render: number,
	x: number
): { [string]: any }
	return {
		window = window,
		kind = kind,
		slot = slot,
		sent = sent,
		arrived = arrived,
		drawn = drawn,
		waited = 0,
		render = render,
		x = x,
		z = 0,
	}
end

-- In the order they are heard, each one's send against its arrival in the comment, and each trip against its reveal's
local HEARD: { Heard } = {
	-- r1: -0.02 s; the reveal at 2 was sent at 1000.12, a 0.04 s trip
	{ report = report(WINDOW, "Drawn", DRAWN, 1000.40, 1000.16, 1000.18, 1.6, 1.6), received = 1000.42 },
	-- r2: another window's, which would give 0.57 s and a 0.01 s trip
	{ report = report(WINDOW + 1, "Drawn", IGNORED, 1001.00, 1000.13, 1000.15, 1.6, 1.6), received = 1000.43 },
	-- r3: 0.01 s, on the newer of its slot's reveals, sent at 1000.22, a 0.05 s trip
	{ report = report(WINDOW, "Drawn", AGAIN, 1000.45, 1000.27, 1000.29, 3.8, 3.8), received = 1000.44 },
	-- r4: -0.02 s; a 0.06 s trip
	{ report = report(WINDOW, "Undrawn", UNDRAWN, 1000.50, 1000.18, 1000.48, 0, 0), received = 1000.52 },
	-- r5: -0.03 s; a teammate's sample, left out
	{
		report = report(WINDOW, "Steady", STEADY, 1000.30, 0, 1000.27, 4.5, 4.5),
		received = 1000.33,
		reason = "Teammate",
	},
	-- r6: -0.01 s; drawn at render 4.5, halfway from 4 to 5, and at 1000.27, 0.4 of the way from 5 to 6
	{ report = report(WINDOW, "Steady", STEADY, 1000.36, 0, 1000.27, 4.5, 4.5), received = 1000.37, reason = "Clear" },
}

-- Whether a slot is sent on a tick: the always-sent enemy throughout, the others from 2, AGAIN hidden at 3
local function sentOn(slot: number, tick: number): boolean
	return slot == STEADY or (tick >= 2 and not (slot == AGAIN and tick == 3))
end

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local Reveals: any = loaded.require(loaded.game:GetService("ServerScriptService").Server.Reveals)

	local timing: any = Reveals.timing(RADIUS, INTERVAL, true)
	timing.window = WINDOW
	local held: { [number]: number } = { [STEADY] = GENERATION }
	local viewing: any = Reveals.viewing(held)

	-- Each slot's root moves along X a stud a tick, and every reveal finds its target on its own tick
	for tick: number = 1, TICKS do
		local at: number = AT + tick * INTERVAL
		local shared: number = SHARED + tick * INTERVAL
		local stamp: any = Reveals.stamp(timing, tick, at, shared, at + SEND, shared + SEND)

		for slot: number = DRAWN, STEADY do
			local id: number = slot + GENERATION * SLOT_IDS
			local sent: boolean = sentOn(slot, tick)
			local reason: string = sent and "Clear" or "Hidden"
			stamp.x[id] = tick
			stamp.z[id] = 0

			Reveals.timeTick(timing, viewing, stamp, slot, id, sent, sent, reason, tick, 0, DISTANCE)
		end
	end

	local reveals: { any } = timing.reveals
	if #reveals ~= 5 then
		return false, `The window made {#reveals} reveals, not five`
	end

	local first: any, ignored: any, older: any, undrawn: any, newer: any = table.unpack(reveals, 1, 5)
	for _, heard: Heard in HEARD do
		Reveals.heard(timing, viewing, heard.report, heard.received, heard.reason)
	end

	-- 1) A report meets its slot's reveal, and the newer of a slot's two takes the slot's one report
	if first.report ~= "Drawn" or viewing.pending[DRAWN] ~= nil then
		return false,
			`The first reveal's report read {first.report}, and it was still waiting: {viewing.pending[DRAWN]}`
	elseif newer.slot ~= AGAIN or newer.report ~= "Drawn" or older.report ~= nil then
		return false, `Of a slot's two reveals the newer's report read {newer.report} and the older's {older.report}`
	end

	-- 2) Another window's report meets nothing, and an Undrawn one marks its reveal undrawn
	if ignored.report ~= nil or viewing.pending[IGNORED] ~= ignored then
		return false, `Another window's report gave its reveal {ignored.report}`
	elseif undrawn.report ~= "Undrawn" then
		return false, `An Undrawn report gave its reveal {undrawn.report}`
	end

	-- 3) The teammate's sample is left out and the other kept, and the bracket comes from the five reports kept
	local line: string = Reveals.timingLine(timing)
	if #timing.samples ~= 1 then
		return false, `The window kept {#timing.samples} samples, not the one that isn't a teammate's`
	elseif not string.find(line, GROUP, 1, true) then
		return false, `The line read "{line}", which does not count "{GROUP}"`
	elseif not string.find(line, SAMPLED, 1, true) then
		return false, `The line read "{line}", which does not sample "{SAMPLED}"`
	elseif not string.find(line, OFFSET, 1, true) then
		return false, `The line read "{line}", which does not bracket "{OFFSET}"`
	end

	return true, nil
end
