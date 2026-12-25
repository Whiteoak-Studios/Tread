--[[
    Standing face to a wall and then leaning into it, the eye keeps the game's
    clearance from the wall's face, the one the server clears and the one the
    owner's prediction publishes alike
--]]

--!strict
local Environment = require("../../Environment")
local Ground = require("../../Fixtures/Acceptance/Ground")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"

local GAP: number = 2 -- Studs from the hull's front to the wall's face at the spawn
local APPROACH: number = 20 -- The most commands the walk to the wall may take
local STOOD: number = 10 -- Commands stood still facing it
local LEANED: number = 12 -- Commands leaned into it, the last 2 of whose states never reach the owner

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local fixtures: any = globals.game:GetService("ServerScriptService").Fixtures.Step
	local step: any = globals.game:GetService("ReplicatedStorage").Packages.Tread.Step
	local Course: any = globals.require(fixtures.Course)
	local Geometry: any = globals.require(fixtures.Geometry)
	local Scene: any = globals.require(fixtures.Scene)
	local Math: any = globals.require(step.Math)
	local Eye: any = globals.require(step.Eye)
	local settings: any = Scene.settings
	local waist: number = Scene.hitShapes.Stand.waist

	local wall: any = Geometry.wall
	local face: number = wall.center.x - wall.size.x / 2
	local spawn: vector = vector.create(face - settings.radius - GAP, Geometry.floor, wall.center.z)

	-- The walk straight at the wall, then the stand, then the lean with the wall on the body's right
	local stretch: string = "walking"
	local rig: any = Ground.new({ spawn = spawn }, function (command: any)
		if stretch == "leaning" then
			command.lean = settings.lean

			return
		end

		command.yaw = Course.east
		if stretch == "walking" then
			command.forward = 1
		end
	end)

	-- The rig's worlds are built with no hit shapes, and without a waist to tilt about a lean moves no eye
	rig.world.waists = { Stand = waist }
	rig.twinWorld.waists = { Stand = waist }

	local server: any = nil
	for _ = 1, APPROACH do
		local corrected: string?
		server, corrected = Ground.frame(rig)
		if corrected then
			return false, corrected
		end

		if server.velocity.x == 0 then
			break
		end
	end

	if server.velocity.x ~= 0 then
		return false, `The walk at the wall was still going at x {server.position.x} after {APPROACH} commands`
	end

	--[[
	    Runs the next command, and gives why the owner was corrected or
	    either realm's eye is anywhere but the clearance off the wall, or nil
	--]]

	local function beside(): string?
		local corrected: string?
		server, corrected = Ground.frame(rig)
		if corrected then
			return corrected
		end

		local eyes: { [string]: vector } = {
			server = Eye.clear(server, rig.twinWorld),
			owner = rig.Predict.eye(),
		}

		for realm: string, eye: vector in eyes do
			if math.abs(face - eye.x - settings.clearance) > Course.tolerance then
				return `{stretch} on command {server.command}, the {realm}'s eye was {face - eye.x} studs off the wall`
			end
		end

		return nil
	end

	stretch = "standing"
	for _ = 1, STOOD do
		local failure: string? = beside()
		if failure then
			return false, failure
		end
	end

	stretch = "leaning"
	for _ = 1, LEANED do
		local failure: string? = beside()
		if failure then
			return false, failure
		end
	end

	-- A lean drops the eye as it tilts about the waist, so each eye's height shows it took the whole lean
	local up: number = Math.quantizeEye(settings.eyeStanding) - waist
	local leaned: number = server.position.y + waist + up * math.cos(math.rad(settings.lean))
	local owner: vector = rig.Predict.eye()
	local failure: string? = Course.near("the server's leaned eye along y", Eye.clear(server, rig.twinWorld).y, leaned)
		or Course.near("the owner's leaned eye along y", owner.y, leaned)
	if failure then
		return false, failure
	end

	return true, nil
end
