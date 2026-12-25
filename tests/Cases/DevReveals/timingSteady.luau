--[[
    The reveal timing's client samples the rigs drawn a while steadily in a
    window, the oldest sample first and a despawn starting a rig's wait
    again, and samples none once the window closes
--]]

--!strict
local TimingRig = require("../../Fixtures/DevReveals/TimingRig")

local START: number = TimingRig.START
local RENDER: number = TimingRig.RENDER

local load: () -> TimingRig.Rig = TimingRig.load
local server: (now: number) -> number = TimingRig.server
local holds: (got: TimingRig.Report?, wanted: TimingRig.Report) -> (boolean, string) = TimingRig.holds

type Report = TimingRig.Report
type Rig = TimingRig.Rig

return function (): (boolean, string | nil)
	-- Steady: from 1 s after a rig's spawn, one sample at least 0.5 s after the last, the oldest sample first and a
	-- rig never sampled before any, and a despawn starts its wait again; none once the window closes
	local steady: Rig = load()
	steady.start()

	local opened: number = START + 1
	steady.at(opened)
	steady.set(3)
	steady.spawn(20, steady.model(10, 20, true), nil)
	steady.poses[20] = true
	steady.at(opened + 0.25)
	steady.spawn(21, steady.model(30, 40, true), nil)
	steady.poses[21] = true

	-- Each frame, seconds after the window opened, and the slot it samples, with that rig's root
	local frames: { { at: number, slot: number?, x: number?, z: number? } } = {
		{ at = 0.5 },
		{ at = 0.9375 },
		{ at = 1, slot = 20, x = 10, z = 20 },
		{ at = 1.25 },
		{ at = 1.5, slot = 21, x = 30, z = 40 },
		{ at = 2, slot = 20, x = 10, z = 20 },
		{ at = 2.5, slot = 21, x = 30, z = 40 }, -- Slot 20 despawned at 2.1 and spawned again at 2.2, at (15, 25)
		{ at = 3, slot = 21, x = 30, z = 40 },
		{ at = 3.25 },
		{ at = 3.5, slot = 20, x = 15, z = 25 },
	}

	for _, frame: { at: number, slot: number?, x: number?, z: number? } in frames do
		if frame.at == 2.5 then
			steady.at(opened + 2.1)
			steady.despawn(20)
			steady.at(opened + 2.2)
			steady.spawn(20, steady.model(15, 25, true), nil)
		end

		local before: number = #steady.reports
		steady.frame(opened + frame.at)

		local fired: Report? = steady.reports[before + 1]
		if frame.slot == nil then
			if fired then
				return false, `{frame.at} s after the window opened a steady sample of slot {fired.slot} went`
			end

			continue
		end

		local sampled: boolean, sampledWhy: string = holds(fired, {
			window = 3,
			kind = "Steady",
			slot = frame.slot,
			sent = server(opened + frame.at),
			arrived = 0,
			drawn = server(opened + frame.at),
			waited = 0,
			render = RENDER,
			x = frame.x,
			z = frame.z,
		})
		if #steady.reports ~= before + 1 or not sampled then
			local count: number = #steady.reports - before
			return false,
				`{frame.at} s after the window opened {count} samples went, not 1 of slot {frame.slot}: {sampledWhy}`
		end
	end

	steady.at(opened + 3.6)
	steady.set(nil)
	local closing: number = #steady.reports
	steady.frame(opened + 4.5)
	if #steady.reports ~= closing then
		return false, "A steady sample went after the window closed"
	end

	return true, nil
end
