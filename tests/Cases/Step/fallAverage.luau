--[[
    A body at rest in the air falls on its first tick by the average of its
    speeds before and after that tick's gravity, half a tick of gravity
    times the tick, within a position quantum
--]]

--!strict
local Environment = require("../../Environment")

local STEP: string = "src/Step/init.luau"
local WORLD: string = "src/Step/World.luau"
local CONSTANTS: string = "src/Constants.luau"
local CASTS: string = "tests/Fixtures/Step/Collision.luau"
local SCENE: string = "tests/Fixtures/Step/Scene.luau"
local RATE: number = 20
local HEIGHT: number = 500 -- Feet in open air, on the quanta

-- Rules that cap no speed
local function rules(_: any, _: any): number
	return math.huge
end

return function (): (boolean, string | nil)
	local Step: any = Environment.load(STEP)
	local World: any = Environment.load(WORLD)
	local Constants: any = Environment.load(CONSTANTS)
	local Scene: any = Environment.load(SCENE)

	local settings: any = Scene.settings
	local world: any = World.new(settings, RATE, Environment.load(CASTS)({}), nil, rules, true)
	local state: any = Scene.state(vector.create(0, HEIGHT, 0), false)

	world.tick = 1
	Step.advance(state, {
		number = 1,
		forward = 0,
		right = 0,
		jump = false,
		crouch = false,
		sprint = false,
		aim = false,
		pressed = { jump = false, crouch = false, sprint = false, aim = false },
		yaw = 0,
		pitch = 0,
		lean = 0,
		headYaw = 0,
		headPitch = 0,
		fields = {},
	}, world)

	local fell: number = state.position.y - HEIGHT
	local expected: number = -settings.gravity * world.delta * world.delta / 2
	if math.abs(fell - expected) > Constants.POSITION_QUANTUM then
		return false, `The first tick of a fall moved {fell}, where {expected} was expected within a quantum`
	end

	return true, nil
end
