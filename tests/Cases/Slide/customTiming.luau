--[[
    Separate settings for the sprint ramp, earned sprint and hold, a
    partial last tick, no slide table and a ramp switched off
--]]

--!strict
local Environment = require("../../Environment")

local SLIDES: string = "tests/Fixtures/Step/Slides.luau"
local QUANTUM: number = 1 / 64

return function (): (boolean, string | nil)
	local Slides: any = Environment.load(SLIDES)
	local start: vector = vector.create(0, Slides.resting, 100)
	local settings: any = Slides.settings({ hold = 0.101, momentum = 0.301 })
	settings.sprintRamp = 0.125 -- Two and a half ticks at 20 Hz
	local world: any = Slides.world(settings)
	local order: any = Slides.command()
	order.forward, order.sprint = 1, true
	local state: any = Slides.state(start, true)

	for tick: number, want: number in { 13.2, 16.4, 18 } do
		Slides.advance(state, world, order, 1)
		if math.abs(Slides.speed(state) - want) > QUANTUM / 2 then
			return false, `A 125 ms ramp gave {Slides.speed(state)} instead of {want} on tick {tick}`
		end
	end

	Slides.advance(state, world, order, 3)
	Slides.crouch(state, world, order)
	if state.strideTicks ~= 0 or Slides.speed(state) ~= settings.crouch then
		return false, "Six sprint ticks earned a slide with a 301 ms threshold"
	end

	state = Slides.state(start, true)
	order.crouch = false
	Slides.advance(state, world, order, 7)
	Slides.crouch(state, world, order)
	Slides.advance(state, world, order, 1)
	if state.mode ~= "Ground" or state.strideTicks ~= 2 then
		return false, "The 101 ms hold did not last past 100 ms"
	end

	Slides.advance(state, world, order, 1)
	if state.mode ~= "Slide" then
		return false, "The seventh sprint tick and third hold tick failed to qualify"
	end

	settings.slide = nil
	order.crouch = false
	for _, instant: boolean in { true, false } do
		settings.sprintRamp = instant and 0 or nil
		local plain: any = Slides.world(settings)
		state = Slides.state(start, true)
		Slides.advance(state, plain, order, 1)
		local expected: number = instant and settings.sprint or 10.8
		if math.abs(Slides.speed(state) - expected) > QUANTUM / 2 then
			return false, `Without a slide, instant {instant} gave {Slides.speed(state)}`
		end

		Slides.advance(state, plain, order, 12)
		order.sprint = false
		Slides.advance(state, plain, order, 1)
		if Slides.speed(state) ~= settings.walk or state.strideTicks ~= 0 then
			return false, "Releasing sprint left the ramp charged"
		end

		order.sprint = true
	end

	return true, nil
end
