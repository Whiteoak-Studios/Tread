--[[
    A jump off a ladder looking above level rises by its launch's upward
    part squared over twice gravity, within a tick's sampling and the step's
    rounding, as a jump from the ground does
--]]

--!strict
local Environment = require("../../Environment")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local APEX: string = "tests/Fixtures/Step/Apex.luau"
local LOOK: number = math.pi / 6 -- Radians above level the jump looks along
local START_X: number = 191.5 -- Feet a few ticks' walk short of the course's ladder
local CLIMB_TICKS: number = 26 -- The walk into the box and a second's climb, which leaves the body partway up
local AIR_TICKS: number = 20 -- Past the jump's apex

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local tread: any = globals.game:GetService("ReplicatedStorage").Packages.Tread
	local fixtures: any = globals.game:GetService("ServerScriptService").Fixtures
	local Course: any = globals.require(fixtures.Step.Course)
	local World: any = globals.require(tread.Step.World)
	local Math: any = globals.require(tread.Step.Math)
	local Apex: any = Environment.load(APEX)

	local world: any = Course.world()
	World.addLadder(world, Course.ladder.cframe, Course.ladder.size)

	local climber: any = Course.state(vector.create(START_X, Course.resting, 0), true)
	local order: any = Course.command()
	order.yaw = Course.east
	order.forward = 1
	Course.advance(climber, world, order, CLIMB_TICKS)
	if climber.mode ~= "Ladder" then
		return false, `The climber walking into the ladder ended {climber.mode}`
	end

	-- Turned away from the ladder, looking above level, a jump launches it off
	local start: number = climber.position.y
	order.forward = 0
	order.yaw = Course.west
	order.pitch = LOOK
	order.jump, order.pressed.jump = true, true

	local apex: number, apexTicks: number = -math.huge, 0
	for tick: number = 1, AIR_TICKS do
		Course.advance(climber, world, order, 1)

		if climber.position.y - start > apex then
			apex, apexTicks = climber.position.y - start, tick
		end
	end

	local settings: any = Course.settings
	local upward: number = settings.ladderJump * Math.sin(LOOK)
	local lowest: number, highest: number = Apex.band(upward, settings.gravity, world.delta, apexTicks)
	if apex < lowest or apex > highest then
		return false, `The ladder jump rose {apex} on tick {apexTicks}, outside {lowest} to {highest}`
	end

	return true, nil
end
