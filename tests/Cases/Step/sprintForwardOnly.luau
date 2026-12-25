--[[
    The rules see the sprint permission on the ground and in the air,
    can narrow it and cap the speed, and cannot grant a sideways sprint
--]]

--!strict
local Environment = require("../../Environment")

local SLIDES: string = "tests/Fixtures/Step/Slides.luau"
local CAP: number = 7 -- Studs/s, below the walk speed
local QUANTUM: number = 1 / 64 -- The velocity's rounding step

return function (): (boolean, string | nil)
	local Slides: any = Environment.load(SLIDES)
	local settings: any = Slides.settings()
	settings.sprintForwardOnly = true
	settings.slide = nil

	local seen: boolean = false
	local permit: boolean = true
	local cap: number = math.huge
	local world: any = Slides.world(settings, function (_: any, allow: any): number
		seen = allow.sprint
		allow.sprint = permit

		return cap
	end)

	for _, grounded: boolean in { true, false } do
		local height: number = grounded and Slides.resting or Slides.resting + settings.standing
		local body: any = Slides.state(vector.create(0, height, 100), grounded)
		local order: any = Slides.command()
		order.sprint, order.right = true, 1
		permit, cap = true, math.huge
		Slides.advance(body, world, order, 1)
		if seen or body.sprint or body.strideTicks ~= 0 then
			return false, `A forced strafe in {body.mode} gave permit {seen} and sprint {body.sprint}`
		end

		order.forward = 1
		Slides.advance(body, world, order, 1)
		if not seen or not body.sprint or body.grounded ~= grounded then
			return false, `A forward diagonal in {body.mode} gave permit {seen} and sprint {body.sprint}`
		end

		permit = false
		Slides.advance(body, world, order, 1)
		if not seen or body.sprint or body.strideTicks ~= 0 then
			return false, `A veto in {body.mode} gave permit {seen} and sprint {body.sprint}`
		end

		if grounded then
			permit, cap = true, CAP
			Slides.advance(body, world, order, 1)
			if math.abs(Slides.speed(body) - CAP) > QUANTUM then
				return false, `A diagonal sprint with a cap of {CAP} moved at {Slides.speed(body)}`
			end
		end
	end

	return true, nil
end
