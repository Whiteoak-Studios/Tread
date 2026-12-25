--[[
    A jump, a 50-stud fall and a walk down a slope pass uncorrected: with
    every tolerance at 0, the server's state for each command is the one the
    owner predicted for it
--]]

--!strict
local Environment = require("../../Environment")
local Ground = require("../../Fixtures/Acceptance/Ground")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"

-- The jump's lane, open floor clear of the tower and the ramp
local LANE_X: number = 20
local LANE_Z: number = 100
local JUMP_FRAMES: number = 40
local JUMP_AT: number = 5 -- The command that presses jump
local LEAST_AIR: number = 10 -- Ticks a jump spends off the ground at the least

local TOWER_SIZE: vector = vector.create(6, 50, 6) -- Standing on the floor at the origin
local FALL_FRAMES: number = 60

local RAMP_Z: number = 60
local RAMP_TILT: number = 25 -- Degrees
local UP_RAMP: number = 80 -- Studs up the ramp's face from its foot the descent starts at
local LIFT: number = 0.5 -- And over the face
local SLOPE_FRAMES: number = 90
local LEAST_DESCENT: number = 15 -- Studs down the walk ends at the least

--[[
    The server's state after each command of a walk ahead along a yaw from a
    spawn, or why the owner was corrected on the way

    @ jumpAt | the command that presses jump, nil for none
--]]

local function walk(options: any, yaw: number, frames: number, jumpAt: number?): ({ any }, string?)
	local commands: number = 0
	local rig: any = Ground.new(options, function (command: any)
		commands += 1
		command.forward = 1
		command.yaw = yaw
		command.jump = commands == jumpAt
	end)

	for _ = 1, frames do
		local _, corrected: string? = Ground.frame(rig)
		if corrected then
			return rig.states, corrected
		end
	end

	return rig.states, nil
end

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local fixtures: any = globals.game:GetService("ServerScriptService").Fixtures.Step
	local Course: any = globals.require(fixtures.Course)
	local Slides: any = globals.require(fixtures.Slides)

	local settings: any = Slides.settings()
	local floor: number = Slides.floor
	local ahead: number = 0

	local parts: { any } = table.clone(Slides.parts)
	local ramp: any = Slides.ramp("Descent", RAMP_Z, RAMP_TILT)
	table.insert(parts, ramp)
	table.insert(parts, {
		name = "Tower",
		center = vector.create(0, floor + TOWER_SIZE.y / 2, 0),
		size = TOWER_SIZE,
		tilt = 0,
	})

	-- 1) The jump, which leaves the ground and lands
	local lane: any = { step = settings, parts = parts, spawn = vector.create(LANE_X, floor, LANE_Z) }
	local jump: { any }, jumpCorrected: string? = walk(lane, ahead, JUMP_FRAMES, JUMP_AT)
	if jumpCorrected then
		return false, `In the jump {jumpCorrected}`
	end

	local airborne: number = 0
	for _, state: any in jump do
		if not state.grounded then
			airborne += 1
		end
	end

	local landed: any = jump[#jump]
	if airborne < LEAST_AIR or not landed.grounded or landed.lands ~= 1 then
		return false, `In the air {airborne} ticks, the jump landed {landed.lands} times and ended in {landed.mode}`
	end

	-- 2) The fall off the tower's top, from at rest on it to at rest on the floor
	local top: any = { step = settings, parts = parts, spawn = vector.create(0, Slides.resting + TOWER_SIZE.y, 0) }
	local fall: { any }, fallCorrected: string? = walk(top, ahead, FALL_FRAMES)
	if fallCorrected then
		return false, `In the fall {fallCorrected}`
	end

	local bottom: any = fall[#fall]
	local ended: string? = Course.near("the fall", bottom.position.y, Slides.resting)
		or Course.near("the drop", fall[1].position.y - bottom.position.y, TOWER_SIZE.y)
		or Course.is("the fall's end on the ground", bottom.grounded, true)
	if ended then
		return false, ended
	end

	-- 3) The descent, on the ground the whole way
	local tilt: number = math.rad(RAMP_TILT)
	local face: vector = vector.create(math.cos(tilt), math.sin(tilt), 0) * UP_RAMP
	local start: vector = vector.create(Slides.rampFoot, floor + LIFT, RAMP_Z) + face
	local slope: any = { step = settings, parts = parts, spawn = start }
	local descent: { any }, slopeCorrected: string? = walk(slope, Slides.west, SLOPE_FRAMES)
	if slopeCorrected then
		return false, `Down the slope {slopeCorrected}`
	end

	for tick: number, state: any in descent do
		if not state.grounded or state.mode ~= "Ground" then
			return false, `Down the slope it was in {state.mode}, grounded {state.grounded}, on tick {tick}`
		end
	end

	local descended: number = descent[1].position.y - descent[#descent].position.y
	if descended < LEAST_DESCENT then
		return false, `The walk down the slope ended {descended} studs lower, not {LEAST_DESCENT} or more`
	end

	return true, nil
end
