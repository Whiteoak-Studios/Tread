--[[
    AntiEsp.asked refuses a call before start, before any answers, after a
    slice since them, and about a slot with no pair, and takes a slot with a
    pair once the answers are taken again
--]]

--!strict
local Environment = require("../../Environment")

local HARNESS: string = "tests/Fixtures/AntiEsp/Harness.luau"
local CONSTANTS: string = "src/Constants.luau"
local SLICE_AT: number = 0.1 -- Seconds on the schedule's clock the probe's one slice runs at

return function (): (boolean, string | nil)
	local Constants: any = Environment.load(CONSTANTS)
	local free: number = Constants.SLOTS - 1 -- A slot no body takes

	-- The refusals: before start, before any answers, after a slice since them, and a slot with no pair
	local Unstarted: any = Environment.load(HARNESS)
	local ran: boolean, message: any = pcall(Unstarted.AntiEsp.asked, { key = { Name = "Nobody" } }, {}, 0)
	if ran or not string.find(`{message}`, "before AntiEsp.start", 1, true) then
		return false, `asked before start gave {message}`
	end

	local Probe: any = Environment.load(HARNESS)
	local probe: any = Probe.new()
	local probed: number = probe:body("Player", vector.create(0, 0, -20))
	local looker: any = probe:viewer("Looker", nil)

	if pcall(Probe.AntiEsp.asked, looker, { probed }, 1) then
		return false, "asked ran before any answers"
	end

	Probe.AntiEsp.isHidden(looker, probed)
	Probe.AntiEsp.answers({ looker })
	probe:slice(SLICE_AT)

	ran, message = pcall(Probe.AntiEsp.asked, looker, { probed }, 1)
	if ran or not string.find(`{message}`, "since the last slice", 1, true) then
		return false, `asked after a slice since the answers gave {message}`
	end

	Probe.AntiEsp.answers({ looker })
	ran, message = pcall(Probe.AntiEsp.asked, looker, { free }, 1)
	if ran or not string.find(`{message}`, `slot {free}`, 1, true) then
		return false, `asked about a slot with no pair gave {message}`
	elseif not pcall(Probe.AntiEsp.asked, looker, { probed }, 1) then
		return false, "asked refused a slot with a pair once the answers were taken again"
	end

	return true, nil
end
