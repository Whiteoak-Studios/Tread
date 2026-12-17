--[[
    Started, the reveal timing's client binds one render step at Last and
    connects each listener once, a second start errors, and with no window
    open its frames report nothing and read no clock, pose or render time
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local TimingRig = require("../../Fixtures/DevReveals/TimingRig")

local ATTRIBUTE: string = TimingRig.ATTRIBUTE
local STEP_NAME: string = "DevRevealTiming"
local START: number = TimingRig.START

local load: () -> TimingRig.Rig = TimingRig.load

type Rig = TimingRig.Rig
type Step = TimingRig.Step

return function (): (boolean, string | nil)
	-- 1) Started, it binds one render step at Last and connects each listener once, and a second start errors
	local rig: Rig = load()
	rig.start()

	local step: Step? = rig.steps[1]
	local last: number = roblox.Enum.RenderPriority.Last.Value
	local listening: { [string]: number } = rig.listening
	if #rig.steps ~= 1 or not step or step.name ~= STEP_NAME or step.priority ~= last then
		return false, `It bound {#rig.steps} render steps, the first {step and step.name} at {step and step.priority}`
	elseif listening.reveal ~= 1 or listening.spawned ~= 1 or listening.despawned ~= 1 then
		return false, `It connected {listening.reveal} reveal and {listening.spawned} spawn listeners, not one each`
	elseif listening.attribute ~= 1 or listening.others ~= 0 then
		return false, `It connected {listening.attribute} listeners on {ATTRIBUTE} and {listening.others} on others`
	end

	local again: boolean = pcall(rig.start)
	if again then
		return false, "A second start ran"
	end

	-- 2) With no window open, a reveal and its drawn rig give nothing, and its frames read no clock, pose or render time
	rig.at(START + 0.1)
	rig.reveal(3, "Player", nil)
	rig.spawn(3, rig.model(1, 1, true), nil)
	rig.poses[3] = true

	for _, now: number in { START + 0.2, START + 1.2, START + 2.4 } do
		rig.frame(now)
	end

	local reads: { pose: number, server: number, render: number } = rig.reads
	if #rig.reports ~= 0 or reads.pose + reads.server + reads.render ~= 0 then
		return false,
			`With no window open it fired {#rig.reports} and read {reads.server} clocks and {reads.pose} poses`
	end

	rig.despawn(3)

	return true, nil
end
