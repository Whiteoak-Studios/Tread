--[[
    A Noclip body set back to Walk inside a wall, or under a heightfield only
    the rest height finds, is pushed out on its first step to one place on the
    server and the owner, and only each change of mode corrects the owner
--]]

--!strict
local Environment = require("../../Environment")
local Harness = require("../../Fixtures/Predict/Harness")

local CONSTANTS: string = "src/Constants.luau"
local COURSE: string = "tests/Fixtures/Step/Course.luau"
local GEOMETRY: string = "tests/Fixtures/Step/Geometry.luau"

local TICKS: number = 30 -- Commands run, past the push-out and the fall after it
local LAG: number = 2 -- Commands the server's state trails the newest by
local DEPTH: number = 2 -- The queue depth each OwnerState gives, inside the band
local NOCLIP: number = 3 -- The command after which the server sets Noclip
local FLIGHT: number = 6 -- The commands after it that fly ahead, and the next one hovers
local WALK: number = NOCLIP + FLIGHT + 1 -- The command after which it sets Walk, so the next runs no tenth-command check
local PITCH: number = 0.5 -- How far up or down the flight looks, in radians
local OPEN_X: number = -20 -- Over the fixture floor, clear of every other part
local OPEN_Z: number = 25

local EXACT: { [string]: number } = { Ground = 0, Air = 0, Swim = 0, Ladder = 0, Rider = 0, Mantle = 0 }

type Arm = {
	spawn: vector, -- Where the body stands before it flies
	yaw: number,
	pitch: number,
	bare: boolean, -- Whether the exact overlap query finds nothing, as over a heightfield that is no part
	within: (feet: vector) -> boolean, -- Whether a body is still inside the wall or under the surface
}

--[[
    Flies one body in and sets it back to Walk, the server's state handed
    back every frame. Gives where the flight left the body, the server's last
    state, and why the two sides did not leave alike, nil when they did
--]]

local function run(arm: Arm): (vector, any, string?)
	-- A snap of 0 leaves no visual error offset, so the drawn body is the predicted one
	local rig: any = Harness.new({ spawn = arm.spawn, tolerances = EXACT, snap = 0 })
	rig.input = function (command: any, sample: number)
		command.yaw = arm.yaw
		command.pitch = arm.pitch
		command.forward = sample > NOCLIP and sample <= NOCLIP + FLIGHT and 1 or 0
		command.fields.slot = 0
		command.fields.shots = {}
	end

	-- One table both worlds cast through
	if arm.bare then
		rig.world.collision.overlap = function (): boolean
			return false
		end
	end

	rig.spawn()

	local places: { [number]: vector } = {} -- Where the owner predicted each command would leave it
	local flown: vector = vector.zero
	local server: any = nil

	for frame: number = 1, TICKS + LAG do
		rig.frames(1)

		local through: number = frame - LAG
		if through >= 1 then
			if server then
				rig.step(server, through, through)
			else
				server = rig.twin(through)
			end

			local feet: vector = server.position
			if feet ~= places[through] then
				return flown, server, `command {through} left the owner at {places[through]} and the server at {feet}`
			end

			if through == NOCLIP then
				server.moveMode = "Noclip"
			elseif through == WALK then
				server.moveMode = "Walk"
				flown = feet
			end

			rig.Predict.receive(rig.owner(server, DEPTH))

			local changes: number = through >= WALK and 2 or through >= NOCLIP and 1 or 0
			if #rig.corrections ~= changes then
				local seen: string = `{#rig.corrections} corrections after {changes} changes of mode`
				return flown, server, `the state for command {through} left {seen}`
			elseif through == WALK and not arm.within(feet) then
				return flown, server, `the flight ended clear at {feet}, so nothing pushes it out`
			elseif through > WALK and arm.within(feet) then
				return flown, server, `command {through} in Walk left it inside at {feet}`
			end
		end

		-- No time is owed, so the body draws at the tick before the newest
		places[frame - 1] = rig.Predict.state().position
	end

	return flown, server, nil
end

return function (): (boolean, string | nil)
	local Course: any = Environment.load(COURSE)
	local Geometry: any = Environment.load(GEOMETRY)
	local settings: any = Course.settings
	local wall: any = Geometry.wall
	local ahead: number = settings.walk * Course.delta * FLIGHT * math.cos(PITCH) -- How far level the flight goes

	local _: vector, inWall: any, trapped: string? = run({
		spawn = vector.create(wall.center.x - ahead, Geometry.floor, wall.center.z),
		yaw = Course.east,
		pitch = PITCH,
		bare = false,
		within = function (feet: vector): boolean
			return math.abs(feet.x - wall.center.x) < wall.size.x / 2 + settings.radius
		end,
	})

	if trapped then
		return false, `In the wall, {trapped}`
	end

	local flown: vector, under: any, sunk: string? = run({
		spawn = vector.create(OPEN_X, Geometry.floor, OPEN_Z),
		yaw = 0,
		pitch = -PITCH,
		bare = true,
		within = function (feet: vector): boolean
			return feet.y < Geometry.floor
		end,
	})

	if sunk then
		return false, `Under the heightfield, {sunk}`
	end

	-- Upward first, so the body under the surface stands on it right over where the flight left it
	local resting: number = Geometry.floor + Environment.load(CONSTANTS).SKIN
	local failure: string? = Course.near("The wall's body's y", inWall.position.y, resting)
		or Course.near("The heightfield's body's y", under.position.y, resting)
		or Course.is("Its grounded", under.grounded, true)
		or Course.is("Its x", under.position.x, flown.x)
		or Course.is("Its z", under.position.z, flown.z)

	if failure then
		return false, failure
	end

	return true, nil
end
