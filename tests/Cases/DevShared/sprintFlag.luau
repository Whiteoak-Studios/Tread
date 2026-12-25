--[[
    The dev game's shared sprint setting through the owner's prediction and
    the server's decoded commands, with the same rules and sprint held
--]]

--!strict
local Harness = require("../../Fixtures/DevShared/Harness")
local Predict = require("../../Fixtures/Predict/Harness")

local DIAGONAL: number = math.sqrt(0.5) -- A full keyboard diagonal before rounding to the wire
local AIM_SPEED: number = 8 -- Studs/s while aiming
local QUANTUM: number = 1 / 64 -- Velocity rounding on each horizontal axis
local SHOT: { [string]: number } = { sequence = 1, class = 0, renderTick = 0, fraction = 0, yaw = 0, pitch = 0 }

type Heading = { forward: number, right: number, ticks: number }

-- Ticks of sprint progress after each change of direction with sprint still held
local HEADINGS: { Heading } = {
	{ forward = 1, right = 0, ticks = 1 },
	{ forward = DIAGONAL, right = -DIAGONAL, ticks = 2 },
	{ forward = DIAGONAL, right = DIAGONAL, ticks = 3 },
	{ forward = 0, right = 1, ticks = 0 },
	{ forward = DIAGONAL, right = DIAGONAL, ticks = 1 },
	{ forward = 0, right = -1, ticks = 0 },
	{ forward = DIAGONAL, right = -DIAGONAL, ticks = 1 },
	{ forward = -1, right = 0, ticks = 0 },
	{ forward = -DIAGONAL, right = -DIAGONAL, ticks = 0 },
	{ forward = -DIAGONAL, right = DIAGONAL, ticks = 0 },
	{ forward = 0.01, right = 0.5, ticks = 1 }, -- Decodes to a single forward step
	{ forward = 0.4, right = -0.3, ticks = 2 },
	{ forward = 0.001, right = 0.9, ticks = 0 }, -- Decodes to a pure strafe
	{ forward = 1, right = 0, ticks = 1 },
	{ forward = 0, right = 0, ticks = 0 },
}

-- The shared setting on, off and absent, with a final aim and shot that always veto a sprint
local function check(shared: any, enabled: boolean?): string?
	local settings: any = table.clone(shared.step)
	settings.sprintForwardOnly = enabled

	local rig: any = Predict.new({ step = settings, rules = shared.rules })
	local aiming: number = #HEADINGS + 1
	local shooting: number = aiming + 1
	rig.input = function (command: any, tick: number)
		local heading: Heading = HEADINGS[tick] or HEADINGS[2]
		command.forward = heading.forward
		command.right = heading.right
		command.sprint = true
		command.aim = tick == aiming
		command.fields.slot = 0
		command.fields.shots = tick == shooting and { SHOT } or {}
	end

	rig.spawn()
	for tick: number = 1, shooting do
		rig.frames(1)
		local state: any = rig.twin(tick)
		local wire: any = rig.wires[tick]
		local label: string = `Setting {enabled}, tick {tick}, axes {wire.moveZ}, {wire.moveX}`
		if rig.checks[tick] ~= rig.hash(state) then
			return `{label} disagreed with prediction`
		end

		local speed: number = vector.magnitude(state.velocity)
		if tick >= aiming then
			if state.sprint or state.strideTicks ~= 0 then
				return `{label} sprinted while aiming or shooting`
			elseif tick == aiming and math.abs(speed - AIM_SPEED) > QUANTUM then
				return `{label} aimed at speed {speed}`
			end
		elseif enabled then
			local ticks: number = HEADINGS[tick].ticks
			if state.sprint ~= (ticks > 0) or state.strideTicks ~= ticks then
				return `{label} gave sprint {state.sprint} after {state.strideTicks} ticks, expected {ticks}`
			end

			local length: number = math.sqrt(wire.moveZ ^ 2 + wire.moveX ^ 2) / rig.Constants.MOVE_STEPS
			local share: number = ticks * rig.delta / settings.sprintRamp
			local stance: number = rig.Math.lerp(settings.walk, settings.sprint, share)
			if math.abs(speed - stance * math.min(1, length)) > QUANTUM then
				return `{label} moved at {speed} with stance speed {stance}`
			end
		elseif not state.sprint then
			return `{label} lost the game's unrestricted sprint`
		end
	end

	return nil
end

return function (): (boolean, string | nil)
	local shared: any = Harness.load().shared
	if shared.step.sprintForwardOnly ~= true then
		return false, "The dev game left sprint direction unrestricted"
	end

	local problem: string? = check(shared, true) or check(shared, false) or check(shared, nil)
	if problem then
		return false, problem
	end

	return true, nil
end
