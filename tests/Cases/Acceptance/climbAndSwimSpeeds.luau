--[[
    A swim and a ladder climb run at the game's own four speeds, plain and
    sprinting, and at the raised ones in a world whose settings raise them; a
    level look climbs at the speed's share up, over the root of 2
--]]

--!strict
local Environment = require("../../Environment")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local RAISED: number = 1.5 -- What the second world's four speeds are times the first's

-- Open water over the pool's floor
local SWIM_X: number = 155
local SWIM_Z: number = 30
local SWIM_TICKS: number = 40 -- Past what the water's ease takes to bring a swimmer up to speed

local WALK_IN: number = 3.5 -- Studs from the climber's feet to the face the ladder stands against
local LEVEL_TICKS: number = 12 -- The walk in and the climb at a level look
local UP_TICKS: number = 6 -- The climb looking straight up
local MEASURED: number = 4 -- The last ticks of each swim and climb, over which the way covered is measured
local UP_LOOK: number = math.pi / 2

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local fixtures: any = globals.game:GetService("ServerScriptService").Fixtures.Step
	local tread: any = globals.game:GetService("ReplicatedStorage").Packages.Tread
	local Casts: any = globals.require(fixtures.Collision)
	local Constants: any = globals.require(tread.Constants)
	local Course: any = globals.require(fixtures.Course)
	local World: any = globals.require(tread.Step.World)
	local slack: number = 2 * Constants.VELOCITY_QUANTUM -- How far an eased speed may stop short of its target

	--[[
	    Why a speed is not the one the settings give, or nil
	--]]

	local function runs(label: string, got: number, want: number): string?
		if math.abs(got - want) <= slack then
			return nil
		end

		return `{label} ran at {got} studs/s, where the settings give {want}`
	end

	--[[
	    Swims ahead at a level look, and gives why it is not at the speed
	    given, or did not cover the way ahead that its velocity says, or nil
	--]]

	local function swim(world: any, sprint: boolean, speed: number): string?
		local state: any = Course.swimmer(vector.create(SWIM_X, Course.float, SWIM_Z))
		local order: any = Course.command()
		order.forward = 1
		order.sprint = sprint
		Course.advance(state, world, order, SWIM_TICKS - MEASURED)
		local from: number = state.position.z
		Course.advance(state, world, order, MEASURED)
		local covered: number = (from - state.position.z) / (MEASURED * world.delta) -- Ahead is along -Z

		local velocity: vector = state.velocity
		local level: number = math.sqrt(velocity.x * velocity.x + velocity.z * velocity.z)
		local label: string = `The swim, sprint {sprint},`
		local failure: string? = Course.is(`{label} mode`, state.mode, "Swim") or runs(label, level, speed)
		if failure then
			return failure
		end

		-- Each tick rounds its place to a quantum, which the slack takes in
		if math.abs(covered - level) > slack then
			return `{label} covered {covered} studs/s ahead, where its velocity is {level}`
		end

		return nil
	end

	--[[
	    Climbs for ticks, and gives why the last of them did not rise at
	    the speed given, or nil
	--]]

	local function rises(label: string, world: any, state: any, order: any, ticks: number, speed: number): string?
		Course.advance(state, world, order, ticks - MEASURED)
		local from: number = state.position.y
		Course.advance(state, world, order, MEASURED)
		local rise: number = (state.position.y - from) / (MEASURED * world.delta)

		return Course.is(`{label} mode`, state.mode, "Ladder") or runs(label, rise, speed)
	end

	--[[
	    Walks onto the ladder and climbs, looking level and then straight
	    up, and gives why either climb is not at the speed given, or nil
	--]]

	local function climb(world: any, sprint: boolean, speed: number): string?
		local grounded: boolean = true
		local state: any = Course.state(vector.create(Course.blockFace - WALK_IN, Course.resting, 0), grounded)
		local order: any = Course.command()
		order.forward = 1
		order.sprint = sprint
		order.yaw = Course.east

		-- Climbing goes along the look plus up, which a level look splits evenly between the two
		local level: string = `The climb at a level look, sprint {sprint},`
		local failure: string? = rises(level, world, state, order, LEVEL_TICKS, speed / math.sqrt(2))
		if failure then
			return failure
		end

		order.pitch = UP_LOOK

		return rises(`The climb looking up, sprint {sprint},`, world, state, order, UP_TICKS, speed)
	end

	--[[
	    A rules function that refuses nothing and caps no speed
	--]]

	local function free(): number
		return math.huge
	end

	--[[
	    Runs all four speeds in a world with these settings, and gives why
	    one is not theirs, or nil
	--]]

	local function follows(settings: any): string?
		local isServer: boolean = true
		local world: any = World.new(settings, 1 / Course.delta, Casts(Course.parts), Course.water, free, isServer)
		World.addLadder(world, Course.ladder.cframe, Course.ladder.size)

		local plain: boolean, sprint: boolean = false, true

		return swim(world, plain, settings.swim)
			or swim(world, sprint, settings.swimSprint)
			or climb(world, plain, settings.ladder)
			or climb(world, sprint, settings.ladderSprint)
	end

	local raised: any = table.clone(Course.settings)
	raised.swim *= RAISED
	raised.swimSprint *= RAISED
	raised.ladder *= RAISED
	raised.ladderSprint *= RAISED

	local failure: string? = follows(Course.settings)
	if failure then
		return false, failure
	end

	failure = follows(raised)
	if failure then
		return false, `With the speeds times {RAISED}: {failure}`
	end

	return true, nil
end
