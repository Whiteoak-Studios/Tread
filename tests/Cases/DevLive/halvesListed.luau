--[[
    LateRevealsHalves is listed just after LateReveals, outside Run all's
    queue, for its seeds in whole minutes, its name inside the run event's
    bytes, saved as a single run, and its module a scenario's function
--]]

--!strict
local Halves = require("../../Fixtures/DevLive/Halves")

local NAME: string = Halves.NAME
local BEFORE: string = Halves.BEFORE
local NAME_BYTES: number = 32 -- The run event's name, string(1..32) in dev/Schemas/Dev.volt
local SECONDS_A_MINUTE: number = 60

type Mounted = Halves.Mounted

return function (): (boolean, string | nil)
	local happy: Mounted, LiveRuns: any, config: any, full: any = Halves.happy()

	-- Listed just after LateReveals, which keeps its minutes and its place in the queue, out of Run all's queue, for
	-- its seeds in whole minutes, so the gates queue's line fits the panel, its name inside the run event's bytes,
	-- saved as a single run, and its module a scenario's function
	local listed: any = nil
	local plain: any = nil
	local at: number = 0
	local before: number = 0
	for index: number, run: any in LiveRuns.runs do
		if run.name == NAME then
			listed = run
			at = index
		elseif run.name == BEFORE then
			plain = run
			before = index
		end
	end

	local seedMinutes: number = #full.seeds * (full.warmup + full.window) / SECONDS_A_MINUTE
	if listed == nil or plain == nil then
		return false, `The panel doesn't list both {BEFORE} and {NAME}`
	elseif at ~= before + 1 then
		return false, `The panel lists {NAME} at {at}, not just after {BEFORE} at {before}`
	elseif table.find(LiveRuns.queue, NAME) then
		return false, `Run all's queue runs {NAME}, which only the gates' queue runs`
	elseif not table.find(LiveRuns.queue, BEFORE) then
		return false, `Run all's queue no longer runs {BEFORE}`
	elseif #NAME > NAME_BYTES then
		return false, `{NAME} is {#NAME} B, past the run event's {NAME_BYTES}`
	elseif listed.minutes ~= math.ceil(seedMinutes) then
		return false, `The panel lists {NAME} as {listed.minutes} minutes, not its {seedMinutes} rounded up`
	elseif plain.minutes ~= seedMinutes then
		return false, `The panel lists {BEFORE} as {plain.minutes} minutes, not {seedMinutes}`
	elseif not table.find(config.saved, NAME) then
		return false, `{NAME}'s report is not saved as a single run's`
	elseif type(happy.scenario) ~= "function" then
		return false, `{NAME}'s module gives a {type(happy.scenario)}, not a scenario's function`
	end

	return true, nil
end
