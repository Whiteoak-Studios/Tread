--[[
    An earned crouch hold through a turn and a wall, then the releases,
    rules and lost movement that must cancel it without saving any speed
--]]

--!strict
local Environment = require("../../Environment")

local SLIDES: string = "tests/Fixtures/Step/Slides.luau"
local SPRINT_TICKS: number = 10 -- Half a second at the fixture's 20 Hz
local ANGLE_ERROR: number = 0.05 -- Degrees, for quantized velocity
local QUANTUM: number = 1 / 64

return function (): (boolean, string | nil)
	local Slides: any = Environment.load(SLIDES)
	local settings: any = Slides.settings({ hold = 0.2, momentum = 0.5 })
	local veto: string? = nil
	local cap: number = math.huge
	local world: any = Slides.world(settings, function (_: any, allow: any): number
		if veto then
			allow[veto] = false
		end

		return cap
	end)

	local function moving(x: number, z: number, forward: number): (any, any)
		local state: any = Slides.state(vector.create(x, Slides.resting, z), true)
		local order: any = Slides.command()
		order.forward, order.sprint = forward, true
		Slides.advance(state, world, order, SPRINT_TICKS)

		return state, order
	end

	-- A quarter-turn during the hold is limited by the same steering rate as the slide
	local body: any, turn: any = moving(0, 100, 1)
	turn.forward, turn.right, turn.sprint = 0, 1, false
	Slides.crouch(body, world, turn)
	local angle: number = math.deg(math.atan2(body.velocity.x, -body.velocity.z))
	if math.abs(angle - settings.slide.steer * world.delta) > ANGLE_ERROR then
		return false, `The first hold tick turned {angle} degrees`
	elseif math.abs(Slides.speed(body) - settings.sprint) > QUANTUM then
		return false, `The hold turned at {Slides.speed(body)}`
	end

	-- A wall just over one hold tick away takes all horizontal speed before the slide
	local wall: any = Slides.wall
	local face: number = wall.center.z + wall.size.z / 2
	local distance: number = (SPRINT_TICKS + 1.5) * settings.sprint * world.delta
	local blocked: any, into: any = moving(wall.center.x, face + settings.radius + distance, 1)
	Slides.crouch(blocked, world, into)
	if blocked.strideTicks ~= 1 then
		return false, "The wall was reached before the hold"
	end

	Slides.advance(blocked, world, into, 1)
	if blocked.strideTicks ~= 0 or Slides.speed(blocked) ~= 0 then
		return false, `The wall left {blocked.strideTicks} ticks at {Slides.speed(blocked)}`
	end

	into.forward, into.right = 0, 1
	Slides.advance(blocked, world, into, SPRINT_TICKS)
	if blocked.mode ~= "Ground" or Slides.speed(blocked) ~= settings.crouch then
		return false, "Turning away from the wall restored lost momentum"
	end

	-- Even at full speed on the final tick, neither standing still nor creeping can charge the sprint
	for _, input: number in { 0, 0.01 } do
		local slow: any, move: any = moving(0, 100, input)
		move.forward = 1
		Slides.advance(slow, world, move, 1)
		Slides.crouch(slow, world, move)
		if slow.strideTicks ~= 0 or Slides.speed(slow) ~= settings.crouch then
			return false, `Moving at {input} input earned a slide in one sprint tick`
		end
	end

	-- Standable footing steeper than the game's walkable limit earns no sprint
	local ramp: any = Slides.ramps.steep
	local x: number = Slides.rampFoot + 40
	local y: number = Slides.floor + (x + settings.radius - Slides.rampFoot) * math.tan(math.rad(ramp.tilt))
	local steep: any = Slides.state(vector.create(x, y + 0.5, ramp.center.z), false)
	local downhill: any = Slides.command()
	local original: number = settings.walkable
	settings.walkable = 0.99
	Slides.advance(steep, world, downhill, SPRINT_TICKS)
	downhill.forward, downhill.sprint, downhill.yaw = 1, true, Slides.west
	Slides.advance(steep, world, downhill, SPRINT_TICKS)
	if not steep.grounded or steep.groundNormal.y >= settings.walkable or steep.strideTicks ~= 0 then
		return false, `The slope left ground {steep.grounded} at {steep.groundNormal.y} with {steep.strideTicks} ticks`
	end

	settings.walkable = original
	for _, reason: string in { "idle", "cap", "jump", "park", "sprint", "press", "slide", "crouch", "downed" } do
		local state: any, order: any = moving(0, 100, 1)
		order.sprint = false
		Slides.crouch(state, world, order)
		if state.strideTicks ~= 1 then
			return false, `No qualified hold before {reason}`
		end

		if reason == "idle" then
			order.forward = 0
		elseif reason == "cap" then
			cap = settings.walk
		elseif reason == "jump" then
			order.jump, order.pressed.jump = true, true
		elseif reason == "park" then
			state.moveMode = "Parked"
		elseif reason == "sprint" then
			order.sprint, order.pressed.sprint = true, true
		elseif reason == "press" then
			order.pressed.crouch = true
		elseif reason == "downed" then
			state.posture = "Downed"
		else
			veto = reason
		end

		Slides.advance(state, world, order, 1)
		if state.strideTicks ~= 0 or state.mode == "Slide" then
			return false, `After {reason} the hold had {state.strideTicks} ticks in {state.mode}`
		elseif reason == "cap" and Slides.speed(state) > cap then
			return false, "A pending hold overrode a game speed cap"
		end

		veto, cap = nil, math.huge
		order.jump, order.forward, state.moveMode = false, 1, "Walk"
		Slides.advance(state, world, order, SPRINT_TICKS)
		if state.strideTicks ~= 0 or state.mode == "Slide" then
			return false, `The hold resumed after {reason}`
		end
	end

	return true, nil
end
