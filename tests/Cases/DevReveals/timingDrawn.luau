--[[
    In a window, the reveal timing's client reports a remote player's reveal
    Drawn on the frame its rig first stands drawn and Undrawn past its wait,
    nothing for its own slot or an NPC, and across the window's close
--]]

--!strict
local TimingRig = require("../../Fixtures/DevReveals/TimingRig")

local START: number = TimingRig.START
local RENDER: number = TimingRig.RENDER
local OWN: number = 0 -- The local player's slot

local load: () -> TimingRig.Rig = TimingRig.load
local server: (now: number) -> number = TimingRig.server
local holds: (got: TimingRig.Report?, wanted: TimingRig.Report) -> (boolean, string) = TimingRig.holds

type Report = TimingRig.Report
type Rig = TimingRig.Rig
type StandIn = TimingRig.StandIn

return function (): (boolean, string | nil)
	local rig: Rig = load()
	rig.start()

	-- 1) Window 7: a fresh rig spawned out of the Workspace gives nothing on its first frame, then one Drawn on the frame
	-- it stands drawn, stamped with both clocks and waited on the client's own
	rig.at(START + 3)
	rig.set(7)

	local fresh: StandIn = rig.model(3, 4, false)
	rig.at(START + 3.010)
	rig.reveal(5, "Player", nil)
	rig.spawn(5, fresh, nil)
	rig.poses[5] = true

	rig.frame(START + 3.026)
	if #rig.reports ~= 0 then
		return false, "A fresh rig out of the Workspace was reported on its spawn's frame"
	end

	fresh.inside = true
	rig.frame(START + 3.043)
	rig.frame(START + 3.060)

	local drawnAt: number = server(START + 3.043)
	local first: boolean, firstWhy: string = holds(rig.reports[1], {
		window = 7,
		kind = "Drawn",
		slot = 5,
		sent = drawnAt,
		arrived = server(START + 3.010),
		drawn = drawnAt,
		waited = 0.033,
		render = RENDER,
		x = 3,
		z = 4,
	})
	if #rig.reports ~= 1 or not first then
		return false,
			`A fresh rig drawn on its second frame gave {#rig.reports} reports, not 1, and of the first {firstWhy}`
	end

	rig.despawn(5)

	-- 2) A frozen rig, left in the Workspace by its hide, gives nothing on its reveal until its thaw's spawn, then Drawn
	-- on that frame
	local frozen: StandIn = rig.model(5, 6, true)
	rig.at(START + 3.1)
	rig.spawn(6, frozen, nil)
	rig.poses[6] = true
	rig.at(START + 3.2)
	rig.despawn(6)
	rig.at(START + 3.3)
	rig.reveal(6, "Player", nil)
	rig.frame(START + 3.316)
	rig.frame(START + 3.333)
	if #rig.reports ~= 1 then
		return false, "A frozen rig was reported before its thaw's spawn"
	end

	rig.at(START + 3.35)
	rig.spawn(6, frozen, nil)
	rig.frame(START + 3.35)

	local thawed: boolean, thawedWhy: string = holds(rig.reports[2], {
		window = 7,
		kind = "Drawn",
		slot = 6,
		sent = server(START + 3.35),
		arrived = server(START + 3.3),
		drawn = server(START + 3.35),
		waited = 0.05,
		render = RENDER,
		x = 5,
		z = 6,
	})
	if #rig.reports ~= 2 or not thawed then
		return false, `A frozen rig's thaw gave {#rig.reports - 1} reports, not 1, and of the first {thawedWhy}`
	end

	rig.despawn(6)

	-- 3) A reveal whose rig never stands drawn gives one Undrawn 2 s after it came, with no render time or place
	rig.at(START + 4)
	rig.reveal(8, "Player", nil)
	rig.spawn(8, rig.model(7, 8, false), nil)
	rig.poses[8] = true

	rig.frame(START + 5.99)
	if #rig.reports ~= 2 then
		return false, "A reveal not drawn was reported 1.99 s after it came"
	end

	rig.frame(START + 6)
	rig.frame(START + 6.5)

	local undrawn: boolean, undrawnWhy: string = holds(rig.reports[3], {
		window = 7,
		kind = "Undrawn",
		slot = 8,
		sent = server(START + 6),
		arrived = server(START + 4),
		drawn = 0,
		waited = rig.config.wait,
		render = 0,
		x = 0,
		z = 0,
	})
	if #rig.reports ~= 3 or not undrawn then
		return false,
			`A reveal never drawn gave {#rig.reports - 2} reports by 2.5 s, not 1, and of the first {undrawnWhy}`
	end

	rig.despawn(8)

	-- 4) The local player's own reveal and an NPC's, each drawn, give nothing, nor do their rigs' steady samples
	rig.at(START + 7)
	rig.reveal(OWN, "Player", rig.player)
	rig.spawn(OWN, rig.model(9, 9, true), rig.player)
	rig.reveal(9, "Npc", nil)
	rig.spawn(9, rig.model(9, 10, true), nil, "Npc")
	rig.poses[OWN] = true
	rig.poses[9] = true

	rig.frame(START + 7.1)
	rig.frame(START + 9.5)
	if #rig.reports ~= 3 then
		local extra: Report = rig.reports[4]
		return false, `The own slot's or an NPC's reveal gave a {extra.kind} report of slot {extra.slot}`
	end

	rig.despawn(OWN)
	rig.despawn(9)

	-- 5) A reveal heard before its window closes is still reported, with that window's number, and one heard after the
	-- close gives nothing
	local late: StandIn = rig.model(11, 12, false)
	rig.at(START + 10)
	rig.reveal(11, "Player", nil)
	rig.spawn(11, late, nil)
	rig.poses[11] = true
	rig.at(START + 10.2)
	rig.set(nil)

	rig.frame(START + 10.25)
	late.inside = true
	rig.frame(START + 10.3)

	rig.at(START + 10.4)
	rig.reveal(12, "Player", nil)
	rig.spawn(12, rig.model(13, 14, true), nil)
	rig.poses[12] = true
	rig.frame(START + 10.5)
	rig.frame(START + 12.6)

	local closed: boolean, closedWhy: string =
		holds(rig.reports[4], { window = 7, kind = "Drawn", slot = 11, drawn = server(START + 10.3), x = 11, z = 12 })
	if #rig.reports ~= 4 or not closed then
		return false,
			`Across the window's close it gave {#rig.reports - 3} reports, not 1, and of the first {closedWhy}`
	end

	return true, nil
end
