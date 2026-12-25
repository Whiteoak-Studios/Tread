--[[
    Sprint timing survives the ground solver's uphill projection, with the
    same velocity as a game without sliding. A wall still drains momentum,
    and the start speed for a slide is always the real horizontal speed
--]]

--!strict
local Environment = require("../../Environment")

local SLIDES: string = "tests/Fixtures/Step/Slides.luau"
local RATES: { number } = { 20, 30, 60 }
local UPHILL: number = 30 -- Degrees above level
local FROM_FOOT: number = 10 -- Horizontal studs up the incline
local LIFT: number = 0.5 -- Clearance before the settling fall
local MINIMUM: number = 15 -- Above the 13.5 studs/s a full 18 studs/s sprint carries horizontally here

local function uphill(Slides: any, rate: number, start: number): string?
	local settings: any = Slides.settings({ start = start, hold = 0.2, momentum = 0.5, maxSlope = 35 })
	settings.sprintRamp = nil
	local plain: any = table.clone(settings)
	plain.slide = nil
	local parts: { any } = { Slides.parts[1], Slides.ramp("Up", 0, UPHILL, 0) }
	local world: any = Slides.world(settings, nil, rate, parts)
	local reference: any = Slides.world(plain, nil, rate, parts)
	local y: number = Slides.floor + (FROM_FOOT + settings.radius) * math.tan(math.rad(UPHILL))
	local feet: vector = vector.create(FROM_FOOT, y + LIFT, 0)
	local runner: any = Slides.state(feet, false)
	local control: any = Slides.state(feet, false)
	local run: any = Slides.command()
	local move: any = Slides.command()
	Slides.advance(runner, world, run, rate)
	Slides.advance(control, reference, move, rate)
	if not runner.grounded or runner.groundNormal.x >= 0 then
		return "Failed to stand on the incline"
	end

	run.sprint, run.forward, run.yaw = true, 1, Slides.east
	move.sprint, move.forward, move.yaw = true, 1, Slides.east
	for tick: number = 1, rate do
		Slides.advance(runner, world, run, 1)
		Slides.advance(control, reference, move, 1)
		if runner.strideTicks ~= tick or runner.velocity ~= control.velocity or runner.position ~= control.position then
			return `Uphill tick {tick} at start {start} had {runner.strideTicks} ticks, {runner.velocity} vs {control.velocity}`
		end
	end

	if Slides.speed(runner) >= start or runner.velocity.x ~= 13.5 then
		return `The 30 degree incline gave horizontal speed {Slides.speed(runner)}`
	end

	Slides.crouch(runner, world, run)
	if runner.mode ~= "Ground" or runner.posture ~= "Crouch" or runner.strideTicks ~= 0 then
		return "Projected sprint speed qualified a slow uphill crouch"
	end

	return nil
end

-- At this quantized start the sweep reaches the incline one tick before the feet leave the floor
local function seam(Slides: any): string?
	local settings: any = Slides.settings({ hold = 0.2, momentum = 0.5 })
	settings.sprintRamp = nil
	local parts: { any } = { Slides.parts[1], Slides.ramp("Up", 0, UPHILL, 0) }
	local world: any = Slides.world(settings, nil, 20, parts)
	local body: any = Slides.state(vector.create(-1.9296875, Slides.resting, 0), true)
	local run: any = Slides.command()
	run.sprint, run.forward, run.yaw = true, 1, Slides.east
	Slides.advance(body, world, run, 1)
	if body.groundNormal.y ~= 1 or body.velocity.y <= 0 then
		return "The seam needs an uphill move with the feet still on level ground"
	end

	Slides.advance(body, world, run, 1)
	if body.strideTicks ~= 2 or body.groundNormal.y >= 1 then
		return "Crossing the seam restarted the sprint"
	end

	return nil
end

local function blocked(Slides: any, rate: number): string?
	local settings: any = Slides.settings({ hold = 0.2, momentum = 0.5 })
	settings.sprintRamp = nil
	local world: any = Slides.world(settings, nil, rate)
	local wall: any = Slides.wall
	local face: number = wall.center.z + wall.size.z / 2
	local feet: vector = vector.create(wall.center.x, Slides.resting, face + settings.radius + settings.sprint / 2)
	local body: any = Slides.state(feet, true)
	local order: any = Slides.command()
	order.sprint, order.forward = true, 1
	Slides.advance(body, world, order, rate / 2)
	if body.strideTicks ~= rate / 2 then
		return "The runner never earned a sprint before reaching the wall"
	end

	Slides.advance(body, world, order, rate / 2)
	if body.strideTicks ~= 0 or Slides.speed(body) ~= 0 then
		return `The wall left {body.strideTicks} ticks at {Slides.speed(body)}`
	end

	order.yaw = Slides.east
	Slides.advance(body, world, order, 1)
	if body.strideTicks ~= 1 or Slides.speed(body) >= settings.slide.start then
		return "Turning away from the wall retained sprint momentum"
	end

	return nil
end

return function (): (boolean, string | nil)
	local Slides: any = Environment.load(SLIDES)
	local crossing: string? = seam(Slides)
	if crossing then
		return false, crossing
	end

	for _, rate: number in RATES do
		local problem: string? = uphill(Slides, rate, MINIMUM) or uphill(Slides, rate, 18) or blocked(Slides, rate)
		if problem then
			return false, `{rate} Hz. {problem}`
		end
	end

	return true, nil
end
