--[[
    The reveal timing's client paces more reveals drawn in one frame than
    its rate saves up: what it saves fires at once, then the rest as it
    refills, each stamped with the server's clock as it goes
--]]

--!strict
local TimingRig = require("../../Fixtures/DevReveals/TimingRig")

local START: number = TimingRig.START
local FRAME: number = 1 / 16 -- Seconds between the paced frames, which every sum below holds exactly
local EXTRA: number = 5 -- Reveals drawn at once past what the rate saves up

local load: () -> TimingRig.Rig = TimingRig.load
local server: (now: number) -> number = TimingRig.server
local holds: (got: TimingRig.Report?, wanted: TimingRig.Report) -> (boolean, string) = TimingRig.holds

type Rig = TimingRig.Rig

return function (): (boolean, string | nil)
	-- Paced: more reveals drawn in one frame than the rate saves up fire what it saves, then the rest as it refills,
	-- each stamped with the server's clock as it goes and keeping its draw's
	local paced: Rig = load()
	paced.start()

	local perSecond: number = paced.config.rate.perSecond
	local saved: number = paced.config.rate.burst

	local opening: number = START + 1
	paced.at(opening)
	paced.set(4)
	for slot: number = 30, 29 + saved + EXTRA do
		paced.reveal(slot, "Player", nil)
		paced.spawn(slot, paced.model(slot, slot, true), nil)
		paced.poses[slot] = true
	end

	local ran: number = 0
	local drawnFirst: number = server(opening + FRAME)
	while #paced.reports < saved + EXTRA and ran < saved + EXTRA do
		ran += 1
		local before: number = #paced.reports
		local now: number = opening + ran * FRAME
		paced.frame(now)

		local due: number = saved + math.min(EXTRA, math.floor((ran - 1) * perSecond * FRAME))
		if #paced.reports ~= due then
			return false, `By paced frame {ran}, {#paced.reports} reports had fired, not {due}`
		end

		local newest: boolean, newestWhy: string =
			holds(paced.reports[#paced.reports], { window = 4, kind = "Drawn", sent = server(now), drawn = drawnFirst })
		if ran > 1 and #paced.reports > before and not newest then
			return false, `Paced frame {ran}'s newest report was wrong: {newestWhy}`
		end
	end

	if #paced.reports ~= saved + EXTRA then
		return false, `{saved + EXTRA} reveals drawn at once fired {#paced.reports} reports in {ran} frames`
	end

	return true, nil
end
