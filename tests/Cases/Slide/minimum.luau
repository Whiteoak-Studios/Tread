--[[
    The minimum uses horizontal motion before downhill acceleration, after
    friction and after rounding velocity to the owner's precision
--]]

--!strict
local Environment = require("../../Environment")

local SLIDES: string = "tests/Fixtures/Step/Slides.luau"
local QUANTUM: number = 1 / 64 -- Studs/s per velocity step
local DISTANCE: number = 17 -- Studs along X from the ramp's foot
local LIFT: number = 0.5 -- Feet above the incline before settling
local SETTLE: number = 10 -- Ticks to reach the ramp
local RATE: number = 20

return function (): (boolean, string | nil)
	local Slides: any = Environment.load(SLIDES)
	local settings: any = Slides.settings()
	local world: any = Slides.world(settings)
	local ramp: any = Slides.ramps.steep
	local height: number = (DISTANCE + settings.radius) * math.tan(math.rad(ramp.tilt))
	local feet: vector = vector.create(Slides.rampFoot + DISTANCE, Slides.floor + height + LIFT, ramp.center.z)
	local body: any = Slides.state(feet, false)
	local order: any = Slides.command()
	Slides.advance(body, world, order, SETTLE)
	if not body.grounded or body.groundNormal.x >= 0 then
		return false, "The downhill case missed the ramp"
	end

	order.crouch = true
	body.mode, body.posture = "Slide", "Crouch"
	local minimum: number = settings.slide.stop
	local slow: any = table.clone(body)
	slow.velocity = vector.create(QUANTUM - minimum, settings.sprint, 0)
	Slides.advance(slow, world, order, 1)
	if slow.mode ~= "Ground" or slow.posture ~= "Crouch" or Slides.speed(slow) ~= 0 then
		return false, "Downhill acceleration revived a slide below its horizontal minimum"
	end

	body.velocity = vector.create(-minimum, 0, 0)
	Slides.advance(body, world, order, 1)
	if body.mode ~= "Slide" or Slides.speed(body) <= minimum then
		return false, "A slide exactly at the minimum failed to gain speed downhill"
	end

	-- The raw and rounded speeds sit on opposite sides of the cutoff in each direction
	for _, beforeRounding: boolean in { true, false } do
		local stop: number = beforeRounding and minimum or minimum + QUANTUM / 4
		local loss: number = beforeRounding and QUANTUM * 5 / 4 or QUANTUM * 5 / 8
		local flat: any = Slides.world(Slides.settings({ stop = stop, friction = loss * RATE }), nil, RATE)
		local state: any = Slides.state(vector.create(0, Slides.resting, 100), true)
		state.mode, state.posture = "Slide", "Crouch"
		state.velocity = vector.create(minimum + QUANTUM, 0, 0)
		Slides.advance(state, flat, order, 1)
		if state.mode ~= "Ground" or Slides.speed(state) ~= minimum then
			return false, `At a cutoff of {stop}, the rounded speed was {Slides.speed(state)} in {state.mode}`
		end
	end

	return true, nil
end
