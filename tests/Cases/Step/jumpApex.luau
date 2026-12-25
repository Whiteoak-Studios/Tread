--[[
    A jump from level ground reaches the ruled height at any tick rate: at
    20, 30 and 60 Hz its sampled apex sits within a tick's sampling and the
    step's rounding under its speed squared over twice gravity
--]]

--!strict
local Environment = require("../../Environment")

local STEP: string = "src/Step/init.luau"
local WORLD: string = "src/Step/World.luau"
local APEX: string = "tests/Fixtures/Step/Apex.luau"
local CASTS: string = "tests/Fixtures/Step/Collision.luau"
local SCENE: string = "tests/Fixtures/Step/Scene.luau"
local RATES: { number } = { 20, 30, 60 } -- Ticks a second
local FLOOR: number = 1100
local SKIN: number = 0.02
local SPAN: number = 400 -- The floor's side
local AIRTIME: number = 2 -- Seconds stepped after the jump, past its landing

-- Rules that cap no speed
local function rules(_: any, _: any): number
	return math.huge
end

-- A standing command with no move, and a jump press when asked
local function command(number: number, jump: boolean): any
	return {
		number = number,
		forward = 0,
		right = 0,
		jump = jump,
		crouch = false,
		sprint = false,
		aim = false,
		pressed = { jump = jump, crouch = false, sprint = false, aim = false },
		yaw = 0,
		pitch = 0,
		lean = 0,
		headYaw = 0,
		headPitch = 0,
		fields = {},
	}
end

return function (): (boolean, string | nil)
	local Step: any = Environment.load(STEP)
	local World: any = Environment.load(WORLD)
	local Apex: any = Environment.load(APEX)
	local Scene: any = Environment.load(SCENE)
	local floor: any = {
		name = "Floor",
		center = vector.create(0, FLOOR - 0.5, 0),
		size = vector.create(SPAN, 1, SPAN),
		tilt = 0,
	}

	local settings: any = Scene.settings
	for _, rate: number in RATES do
		local world: any = World.new(settings, rate, Environment.load(CASTS)({ floor }), nil, rules, true)
		local state: any = Scene.state(vector.create(0, FLOOR + SKIN, 0), true)

		-- One tick at rest puts the feet on the quanta the jump then rises from
		world.tick = 1
		Step.advance(state, command(1, false), world)
		local start: number = state.position.y

		local apex: number, apexTicks: number = -math.huge, 0
		for tick: number = 1, AIRTIME * rate do
			world.tick = tick + 1
			Step.advance(state, command(tick + 1, tick == 1), world)

			if state.position.y - start > apex then
				apex, apexTicks = state.position.y - start, tick
			end
		end

		local lowest: number, highest: number = Apex.band(settings.jump, settings.gravity, world.delta, apexTicks)
		if apex < lowest or apex > highest then
			return false, `At {rate} Hz the jump's apex rose {apex} on tick {apexTicks}, outside {lowest} to {highest}`
		elseif not state.grounded then
			return false, `At {rate} Hz the jump never landed within {AIRTIME} s`
		end
	end

	return true, nil
end
