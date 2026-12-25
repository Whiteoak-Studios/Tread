--[[
    A ceiling over one corner of the crouched hull alone keeps a player who
    lets go of crouch crouched, on the server and in the owner's prediction
    alike, until the hull has left it
--]]

--!strict
local Environment = require("../../Environment")
local Ground = require("../../Fixtures/Acceptance/Ground")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"

-- Open floor, clear of every fixture part along -Z and -X
local START_X: number = -20
local START_Z: number = 25

local WALKED: number = 10 -- Commands walked crouched along -Z
local STILL: number = 12 -- Commands stood still under the corner with crouch let go
local LEAVING: number = 10 -- Commands walked along -X, out from under it

local SIDE: number = 4 -- The ceiling's size along X and Z
local THICKNESS: number = 1
local INSIDE: number = 0.25 -- Studs it reaches in over the hull's corner along each axis

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local fixtures: any = globals.game:GetService("ServerScriptService").Fixtures.Step
	local Course: any = globals.require(fixtures.Course)
	local Geometry: any = globals.require(fixtures.Geometry)
	local settings: any = globals.require(fixtures.Scene).settings
	local radius: number = settings.radius

	-- Over the +X, -Z corner of the hull where it stops, its underside between the crouched and the standing height
	local stopZ: number = START_Z - settings.crouch * Course.delta * WALKED
	local edge: number = START_X + radius - INSIDE -- The ceiling's -X edge
	local underside: number = Geometry.floor + (settings.crouched + settings.standing) / 2

	local parts: { any } = table.clone(Geometry.parts)
	table.insert(parts, {
		name = "Corner",
		center = vector.create(edge + SIDE / 2, underside + THICKNESS / 2, stopZ - radius + INSIDE - SIDE / 2),
		size = vector.create(SIDE, THICKNESS, SIDE),
		tilt = 0,
	})

	local commands: number = 0
	local options: any = { parts = parts, spawn = vector.create(START_X, Geometry.floor, START_Z) }
	local rig: any = Ground.new(options, function (command: any)
		commands += 1

		if commands <= WALKED then
			command.forward = 1
			command.crouch = true
		elseif commands > WALKED + STILL then
			command.right = -1
		end
	end)

	local server: any = nil
	for command: number = 1, WALKED + STILL + LEAVING do
		-- A posture is picked where the tick starts, so the hull has room once the tick before took it out
		local clear: boolean = server ~= nil and server.position.x + radius <= edge
		local want: string = clear and "Stand" or "Crouch"

		local corrected: string?
		server, corrected = Ground.frame(rig)
		if corrected then
			return false, corrected
		end

		local owner: string = rig.Predict.state().posture
		if server.posture ~= want or owner ~= want then
			return false, `Command {command} left the server in {server.posture} and the owner in {owner}, not {want}`
		end
	end

	if server.posture ~= "Stand" then
		return false, `The body ended at {server.position}, never out from under the ceiling past x {edge}`
	end

	return true, nil
end
