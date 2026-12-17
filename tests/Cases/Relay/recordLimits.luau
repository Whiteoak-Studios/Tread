--[[
    The relay holds each record to the lean and head cone start was given:
    a lean and a head offset short of their limits reach the client as the
    steps those limits make of them, not as the limits themselves
--]]

--!strict
local Environment = require("../../Environment")

local HARNESS: string = "tests/Fixtures/Relay/Harness.luau"
local CONSTANTS: string = "src/Constants.luau"
local LEANER_AT: vector = vector.create(5, 0, 0)
local LOOKER_AT: vector = vector.create(-5, 0, 0)
local LEAN_STEP: number = 50 -- The step of the lean's limit the leaner stands at, short of Constants.LEAN_STEPS
local HEAD_LEVEL: number = 3 -- The level of the head cone the looker's head yaw sits at, short of HEAD_LEVELS

return function (): (boolean, string | nil)
	local Constants: any = Environment.load(CONSTANTS)
	local Harness: any = Environment.load(HARNESS)
	local harness: any = Harness.new()
	local client: any = harness:viewer("Viewer")
	local limits: { lean: number, headCone: number } = harness.limits

	local leaner: number = harness:spawn("Player", LEANER_AT)
	harness.states[leaner].lean = LEAN_STEP * limits.lean / Constants.LEAN_STEPS

	local looker: number = harness:spawn("Player", LOOKER_AT)
	harness.commands[looker] = {
		pitch = 0,
		headYaw = HEAD_LEVEL * (limits.headCone / Constants.HEAD_LEVELS),
		headPitch = 0,
	}

	harness:run()

	local leaning: any = Harness.find(client.seen.records, leaner)
	local lean: number = LEAN_STEP * limits.lean / Constants.LEAN_STEPS
	if leaning == nil then
		return false, `The leaner in slot {leaner} was sent no record`
	elseif leaning.lean ~= lean then
		return false, `The leaner's record read a lean of {leaning.lean}, not the {lean} its step gives`
	end

	local looking: any = Harness.find(client.seen.records, looker)
	local headYaw: number = HEAD_LEVEL * (limits.headCone / Constants.HEAD_LEVELS)
	if looking == nil then
		return false, `The looker in slot {looker} was sent no record`
	elseif looking.headYaw ~= headYaw then
		return false, `The looker's record read a head yaw of {looking.headYaw}, not the {headYaw} its level gives`
	end

	return true, nil
end
