--[[
    Predict one step at a time from every decoded sprint, hold and slide
    tick, on flat ground, down a ramp and across two hills. Compare the
    entire owner packet through the first tick up the opposite hill
--]]

--!strict
local Environment = require("../../Environment")
local Game = require("../../Fixtures/Codec/Game")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local RATES: { number } = { 20, 30, 60 }
local EMPTY_BYTES: number = 44 -- OwnerState with both game blocks empty
local FROM_FOOT: number = 60 -- Studs up the fixture's ramp
local LIFT: number = 0.5 -- Studs above the ramp before the settling fall
local DISTANCE: number = 17 -- Horizontal studs downhill to the opposite rise
local LIMIT: number = 25 -- Degrees from horizontal, the angle of the first hill
local STEEP: number = 30 -- Still walkable

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local tread: any = globals.game:GetService("ReplicatedStorage").Packages.Tread
	local fixtures: any = globals.game:GetService("ServerScriptService").Fixtures
	local Slides: any = globals.require(fixtures.Step.Slides)
	local Owner: any = globals.require(tread.Codec.OwnerState)
	local State: any = globals.require(tread.Step.State)
	local Fields: any = globals.require(tread.Codec.Fields)
	local layout: any = Fields.compile({ command = {}, rules = {}, server = {}, slot = {}, held = {} })
	local sent: buffer = buffer.create(EMPTY_BYTES)
	local replayed: buffer = buffer.create(EMPTY_BYTES)

	for _, rate: number in RATES do
		for _, course: string in { "floor", "downhill", "equal", "steep", "refused" } do
			local settings: any = Slides.settings()
			settings.slide.momentum, settings.slide.hold, settings.sprintRamp = nil, nil, nil
			local parts: { any }? = nil
			local crossing: boolean = course == "equal" or course == "steep"
			if crossing then
				settings.slide.maxSlope = LIMIT
				local rise: number = course == "equal" and LIMIT or STEEP
				parts = { Slides.parts[1], Slides.ramp("Down", 0, -LIMIT, 0), Slides.ramp("Up", 0, rise, 0) }
			elseif course == "refused" then
				settings.slide.maxSlope = LIMIT
			end

			local world: any = Slides.world(settings, nil, rate, parts)
			local replica: any = Slides.world(settings, nil, rate, parts)
			replica.isServer = false
			local server: any = Slides.state(vector.create(0, Slides.resting, 100), true)
			local owner: any = State.new()
			local order: any = Slides.command()

			if crossing then
				local y: number = Slides.floor + (DISTANCE + settings.radius) * math.tan(math.rad(LIMIT))
				server = Slides.state(vector.create(-DISTANCE, y + LIFT, 0), false)
				order.yaw = Slides.east
				Slides.advance(server, world, order, rate)
				if not server.grounded or server.groundNormal.x <= 0 then
					return false, `The {rate} Hz crossing missed the downhill`
				end
			elseif course ~= "floor" then
				local ramp: any = course == "refused" and Slides.ramps.steeper or Slides.ramps.steep
				local tilt: number = math.rad(ramp.tilt)
				local x: number = Slides.rampFoot + FROM_FOOT * math.cos(tilt)
				local y: number = Slides.floor + (x + settings.radius - Slides.rampFoot) * math.tan(tilt)
				server = Slides.state(vector.create(x, y + LIFT, ramp.center.z), false)
				order.yaw = Slides.west
				Slides.advance(server, world, order, rate)
				if not server.grounded or server.groundNormal.x == 0 then
					return false, `The {rate} Hz slope run did not settle on the incline`
				end
			end

			order.forward = 1
			local first: number = rate / 2 + rate / 5
			local crossed: boolean = false
			local ticks: number = crossing and rate * 2 or rate
			for tick: number = 1, ticks do
				order.sprint = tick <= rate / 2
				order.crouch = not order.sprint
				order.pressed.crouch = tick == rate / 2 + 1
				order.pressed.sprint = tick == 1

				local bytes: number = Owner.write(server, sent, 0, layout, Game.limits)
				owner.groundNormal = vector.create(0, -1, 0) -- A reused target must forget the old terrain
				Owner.read(sent, 0, bytes, owner, layout, Game.limits)
				local repeated: any = table.clone(order)
				repeated.pressed = table.clone(order.pressed)
				replica.tick = world.tick

				Slides.advance(server, world, order, 1)
				Slides.advance(owner, replica, repeated, 1)
				Owner.write(server, sent, 0, layout, Game.limits)
				Owner.write(owner, replayed, 0, layout, Game.limits)

				local label: string = `{rate} Hz, {course}, tick {tick}`
				crossed = crossing and server.groundNormal.x < 0
				local sliding: boolean = tick >= first and course ~= "refused" and not (crossed and course == "steep")
				if buffer.tostring(sent) ~= buffer.tostring(replayed) then
					return false, `{label} gave {server.mode} at {server.velocity} vs {owner.mode} at {owner.velocity}`
				elseif (server.mode == "Slide") ~= sliding then
					return false, `{label} gave {server.mode}, expected sliding {sliding}`
				elseif course == "refused" and order.crouch and server.strideTicks ~= 0 then
					return false, `{label} earned a hold on steep ground`
				elseif crossed then
					if
						not server.grounded
						or server.posture ~= "Crouch"
						or Slides.speed(server) <= settings.slide.stop
					then
						return false, `{label} lost speed or ground before reaching the incline`
					end

					break
				end
			end

			if crossing and not crossed then
				return false, `The {rate} Hz {course} run missed the opposite rise`
			end
		end
	end

	return true, nil
end
