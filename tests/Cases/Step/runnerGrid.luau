--[[
    Opposing and glancing runs against the server's live hull grid. Every
    step sees the bodies that already moved, even at more than one hull
    width a tick and with four runners pressing a stationary player
--]]

--!strict
local Environment = require("../../Environment")

local CASTS: string = "tests/Fixtures/Step/Collision.luau"
local COMMAND: string = "src/Codec/Command.luau"
local CONSTANTS: string = "src/Constants.luau"
local HULLS: string = "src/Step/Hulls.luau"
local SCENE: string = "tests/Fixtures/Step/Scene.luau"
local STEP: string = "src/Step/init.luau"

local TICKS: number = 28
local FAST: number = 90 -- Studs a second, 4.5 studs per tick
local OBLIQUE: number = 0.15 -- A sideways component of the approach
local START: number = 9 -- Studs either side of the center
local FLOOR: { [string]: any } = {
	name = "Floor",
	center = vector.create(0, -1, 0),
	size = vector.create(200, 2, 200),
	tilt = 0,
}

return function (): (boolean, string | nil)
	local Casts: any = Environment.load(CASTS)
	local Command: any = Environment.load(COMMAND)
	local Constants: any = Environment.load(CONSTANTS)
	local Hulls: any = Environment.load(HULLS)
	local Scene: any = Environment.load(SCENE)
	local Step: any = Environment.load(STEP)
	local width: number = Scene.settings.radius * 2
	local gap: number = width + Constants.SKIN
	local feet: number = math.round(Constants.SKIN / Constants.POSITION_QUANTUM) * Constants.POSITION_QUANTUM
	local middle: vector = vector.create(0, feet, 0)

	-- Each list starts in slot order and rotates its first slot like the server
	local function run(speed: number, side: number, crowd: boolean): string?
		local bodies: { any } = {}
		local orders: { any } = {}
		local world: any = Scene.world(Casts({ FLOOR }), bodies)
		world.settings = table.clone(world.settings)
		world.settings.sprint = speed

		local function add(x: number, z: number, right: number, forward: number)
			local body: any = Scene.state(vector.create(x, feet, z), true)
			local order: any = Command.new()
			order.sprint = true
			order.forward = forward
			order.right = right
			table.insert(bodies, body)
			table.insert(orders, order)
		end

		add(0, START, side, 1)
		add(0, -START, side, -1)
		if crowd then
			add(START, 0, -1, 0)
			add(-START, 0, 1, 0)
			add(0, 0, 0, 0)
		end
		Hulls.createGrid(world)

		for tick: number = 1, TICKS do
			world.tick = tick
			world.clock = tick
			Hulls.refresh(world)
			for offset: number = 0, #bodies - 1 do
				local place: number = (tick + offset) % #bodies + 1
				local body: any = bodies[place]
				local order: any = orders[place]
				order.number = tick
				order.pressed.sprint = tick == 1

				local _: number, stuck: number? = Step.advance(body, order, world)
				Hulls.moved(world, body)
				if stuck or Hulls.block(body, world) then
					return `Body {place} overlapped or reported stuck at tick {tick} at speed {speed}`
				end
			end

			if bodies[1].position.z - bodies[2].position.z < width then
				return `The opposing bodies crossed at tick {tick} at speed {speed}`
			elseif crowd and bodies[5].position ~= middle then
				return `Four incoming bodies displaced the stationary player at tick {tick}`
			end
		end

		if crowd then
			for index: number = 1, #bodies - 1 do
				local position: vector = bodies[index].position
				local distance: number = math.max(math.abs(position.x), math.abs(position.z))
				if math.abs(distance - gap) > Constants.POSITION_QUANTUM then
					return `Runner {index} finished {distance} studs from the center instead of {gap}`
				end
			end
		else
			local apart: number = bodies[1].position.z - bodies[2].position.z
			if math.abs(apart - gap) > Constants.POSITION_QUANTUM then
				return `Runners stopped {apart} studs apart instead of {gap}`
			elseif bodies[1].velocity.z ~= 0 or bodies[2].velocity.z ~= 0 then
				return "Contact kept a component of velocity into the other runner"
			elseif side > 0 and (bodies[1].velocity.x <= 0 or bodies[2].velocity.x <= 0) then
				return "Glancing contact lost the speed along the face"
			end
		end

		return nil
	end

	local sprint: number = Scene.settings.sprint
	local failed: string? = run(sprint, 0, false)
		or run(FAST, 0, false)
		or run(sprint, OBLIQUE, false)
		or run(FAST, 0, true)

	return failed == nil, failed
end
