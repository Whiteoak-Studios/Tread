--[[
    A player standing still in a doorway a stud wider than the hull stays put
    and keeps out a walker who presses at it for 60 ticks, straight on or at
    an angle that slides along the hull and the frame
--]]

--!strict
local Environment = require("../../Environment")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local TICKS: number = 60
local ROOM: number = 1 -- How much wider than the hull the gap between the jambs is, in studs
local APART: number = 6 -- Studs from the standing player to where the walker starts
local JAMB: vector = vector.create(30, 8, 1) -- Each jamb's size, longer than any slide along it
local ANGLES: { number } = { 0, 30, 45 } -- The walks' turns off straight on, in degrees

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local tread: any = globals.game:GetService("ReplicatedStorage").Packages.Tread
	local fixtures: any = globals.game:GetService("ServerScriptService").Fixtures.Step
	local Casts: any = globals.require(fixtures.Collision)
	local Course: any = globals.require(fixtures.Course)
	local Geometry: any = globals.require(fixtures.Geometry)
	local Harness: any = globals.require(fixtures.Ticks.Harness)
	local Scene: any = globals.require(fixtures.Scene)
	local World: any = globals.require(tread.Step.World)

	local skin: number = globals.require(tread.Constants).SKIN
	local width: number = 2 * Scene.settings.radius
	local aside: number = (width + ROOM + JAMB.x) / 2 -- From the doorway's middle to each jamb's
	local floor: any = Geometry.parts[1] -- The fixture geometry's floor comes first

	-- A jamb of the doorway in the plane z = 0, on one side of its middle at x = 0
	local function jamb(x: number): any
		return { name = "Jamb", center = vector.create(x, Geometry.floor + JAMB.y / 2, 0), size = JAMB, tilt = 0 }
	end

	local collision: any = Casts({ floor, jamb(-aside), jamb(aside) })

	for _, angle: number in ANGLES do
		local world: any = Harness.newWorld(collision)
		local yaw: number = math.rad(angle)
		local middle: vector = vector.create(0, Course.resting, 0)
		local start: vector = middle + vector.create(math.sin(yaw), 0, math.cos(yaw)) * APART
		local standing: any = Scene.state(middle, true)
		local walker: any = Scene.state(start, true)
		World.setBodies(world, { standing, walker })

		local still: any = Course.command()
		local press: any = Course.command()
		press.forward = 1
		press.yaw = yaw

		local met: boolean = false
		for tick: number = 1, TICKS do
			Harness.advance(standing, world, still, 1)
			Harness.advance(walker, world, press, 1)

			-- How far apart the hulls' centers are along the axis they are farthest apart on, both standing on the floor
			local at: vector = walker.position
			local apart: number = math.max(math.abs(at.x), math.abs(at.z))
			if apart < width then
				return false, `At {angle} degrees the walker stood inside the standing player at {at} on tick {tick}`
			elseif at.z - width / 2 < JAMB.z / 2 then
				return false, `At {angle} degrees the walker reached into the doorway at {at} on tick {tick}`
			elseif standing.position ~= middle then
				return false, `At {angle} degrees the standing player moved to {standing.position} on tick {tick}`
			end

			met = met or Course.near("the hulls' distance", apart, width + skin) == nil
		end

		if not met then
			return false, `At {angle} degrees the walker never met the standing player, so this proves nothing`
		end
	end

	return true, nil
end
