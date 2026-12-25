--[[
    The sweep can strike a steep face while the ground snap still sees the
    floor. A glancing touch and a riser cleared by a step let a slide run on
--]]

--!strict
local Environment = require("../../Environment")

local SLIDES: string = "tests/Fixtures/Step/Slides.luau"
local LIMIT: number = 25 -- Degrees above level
local GAP: number = 0.1 -- Studs between the hull and the face before the move
local RISE: number = 0.5 -- Below a single step
local TALL: number = 6 -- Past a single step
local STRIKE: vector = vector.create(18, 0, 9) -- More than the stop speed remains along the face
local GRAZE: vector = vector.create(5, 0, 18)

-- A block with its near edge at X = 0
local function block(height: number, floor: number): any
	return {
		name = "Riser",
		center = vector.create(TALL / 2, floor + height / 2, 0),
		size = vector.create(TALL, height, TALL),
		tilt = 0,
	}
end

return function (): (boolean, string | nil)
	local Slides: any = Environment.load(SLIDES)
	local settings: any = Slides.settings({ maxSlope = LIMIT, friction = 0 })
	local feet: vector = vector.create(-settings.radius - GAP, Slides.resting, 0)
	local order: any = Slides.command()
	order.crouch = true
	local floor: any = Slides.parts[1]
	local hill: any = Slides.ramp("Hill", 0, 55, 0)
	local wall: any = block(TALL, Slides.floor)
	local step: any = block(RISE, Slides.floor)

	for _, part: any in { hill, wall, step } do
		local world: any = Slides.world(settings, nil, nil, { floor, part })
		for _, velocity: vector in { STRIKE, GRAZE } do
			local state: any = Slides.state(feet, true)
			state.mode, state.posture = "Slide", "Crouch"
			state.velocity = velocity
			Slides.advance(state, world, order, 1)

			local expected: string = (part == step or velocity == GRAZE) and "Slide" or "Ground"
			local label: string = `{part.name}, height {part.size.y}, incoming X {velocity.x}`
			if state.mode ~= expected or state.posture ~= "Crouch" or state.groundNormal.y ~= 1 then
				return false, `{label} left {state.mode} on a normal with Y {state.groundNormal.y}`
			elseif state.velocity.z ~= velocity.z or Slides.speed(state) <= settings.slide.stop then
				return false, `{label} lost the motion along the face`
			elseif part == step then
				if state.position.y ~= Slides.resting + RISE or state.velocity.x ~= velocity.x then
					return false, `{label} did not clear the step`
				end
			elseif state.velocity.x ~= 0 or state.position.y ~= Slides.resting then
				return false, `{label} missed the face or left the level floor`
			end
		end
	end

	-- Leave more than start along the face so only the opposing contact can cancel this hold
	local pending: any = Slides.settings({ start = 7, hold = 0.2, maxSlope = LIMIT, steer = 0 })
	local course: any = Slides.world(pending, nil, nil, { floor, hill })
	local runner: any = Slides.state(feet, true)
	runner.velocity = STRIKE
	runner.strideTicks, runner.sprint = 1, true
	order.forward = 1
	Slides.crouch(runner, course, order)
	if runner.strideTicks ~= 0 or runner.mode ~= "Ground" or Slides.speed(runner) <= pending.slide.start then
		return false, `After the face the hold had {runner.strideTicks} ticks at {Slides.speed(runner)}`
	end

	return true, nil
end
