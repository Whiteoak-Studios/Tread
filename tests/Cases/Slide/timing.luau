--[[
    A walking start at three rates, the speed and timer on each sprint and
    crouch tick, an early press and a second slide earned with no cooldown
--]]

--!strict
local Environment = require("../../Environment")

local SLIDES: string = "tests/Fixtures/Step/Slides.luau"
local RATES: { number } = { 20, 30, 60 }
local QUANTUM: number = 1 / 64 -- OwnerState's velocity step
local WALK: number = 10
local SPRINT: number = 18
local RAMP: number = 0.5 -- Seconds, the default sprint and momentum times
local HOLD: number = 0.2 -- Seconds, the default crouch hold

-- The grounded timeline, including the tap and the sprint one tick short
local function timeline(Slides: any, rate: number): string?
	local settings: any = Slides.settings()
	settings.sprintRamp = nil
	settings.slide.momentum = nil
	settings.slide.hold = nil
	settings.slide.cooldown = 2 -- A legacy table must never block an earned second slide

	local world: any = Slides.world(settings, nil, rate)
	local sprint: number = RAMP * rate
	local hold: number = HOLD * rate
	local start: vector = vector.create(0, Slides.resting, 100)
	local state: any = Slides.state(start, true)
	local order: any = Slides.command()
	order.forward = 1
	Slides.advance(state, world, order, 1)
	if Slides.speed(state) ~= WALK then
		return `The walk started at {Slides.speed(state)}`
	end

	order.sprint = true
	for tick: number = 1, sprint do
		Slides.advance(state, world, order, 1)
		local expected: number = WALK + (SPRINT - WALK) * tick / sprint
		if state.strideTicks ~= tick or math.abs(Slides.speed(state) - expected) > QUANTUM / 2 then
			return `Sprint tick {tick} ran at {Slides.speed(state)} with {state.strideTicks} ticks`
		end
	end

	order.sprint = false
	for tick: number = 1, hold do
		order.pressed.crouch = tick == 1
		order.crouch = true
		Slides.advance(state, world, order, 1)
		if state.posture ~= "Crouch" or state.sprint then
			return `Hold tick {tick} left posture {state.posture}, sprint {state.sprint}`
		elseif tick < hold then
			if state.mode ~= "Ground" or state.strideTicks ~= tick or Slides.speed(state) ~= SPRINT then
				return `Hold tick {tick} gave {state.mode} at {Slides.speed(state)} with {state.strideTicks} ticks`
			end
		elseif state.mode ~= "Slide" or state.strideTicks ~= 0 or Slides.speed(state) >= SPRINT then
			return `The hold ended in {state.mode} with {state.strideTicks} ticks at {Slides.speed(state)}`
		end
	end

	order.crouch = false
	Slides.advance(state, world, order, 1)
	order.sprint = true
	Slides.advance(state, world, order, sprint)
	Slides.crouch(state, world, order)
	Slides.advance(state, world, order, hold - 1)
	if state.mode ~= "Slide" then
		return `A fresh sprint and hold left {state.mode} on the second attempt`
	end

	for _, short: boolean in { false, true } do
		local body: any = Slides.state(start, true)
		local move: any = Slides.command()
		move.sprint, move.forward = true, 1
		Slides.advance(body, world, move, short and sprint - 1 or sprint)
		if Slides.speed(body) < settings.slide.start then
			return "The short sprint missed the speed threshold, so the timer went untested"
		end

		Slides.crouch(body, world, move)
		if body.posture ~= "Crouch" or body.mode ~= "Ground" then
			return `The first crouch tick gave {body.mode} and {body.posture}`
		end

		if short then
			if body.strideTicks ~= 0 or Slides.speed(body) ~= settings.crouch then
				return "A sprint one tick short kept its momentum"
			end
		else
			Slides.advance(body, world, move, hold - 2)
			move.crouch = false
			Slides.advance(body, world, move, 1)
			if body.posture ~= "Stand" or body.strideTicks ~= 0 then
				return "A release one tick early carried its hold across standing"
			end

			Slides.crouch(body, world, move)
		end

		for _ = 1, rate do
			Slides.advance(body, world, move, 1)
			if body.mode ~= "Ground" or body.strideTicks ~= 0 then
				return "A continued or repeated crouch earned a slide without another sprint"
			end
		end
	end

	return nil
end

return function (): (boolean, string | nil)
	local Slides: any = Environment.load(SLIDES)
	for _, rate: number in RATES do
		local failure: string? = timeline(Slides, rate)
		if failure then
			return false, `{rate} Hz. {failure}`
		end
	end

	return true, nil
end
