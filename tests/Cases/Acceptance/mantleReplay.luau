--[[
    A player who walks at a ledge below the mantle cap, or exactly at it, and
    presses jump stands on its top on the server, and with every tolerance at
    0 no state of the walk, the mantle or its end corrects the owner
--]]

--!strict
local Environment = require("../../Environment")
local Harness = require("../../Fixtures/Predict/Harness")

local COURSE: string = "tests/Fixtures/Step/Course.luau"
local BACK: number = 3 -- Studs the walk starts from where the ledge's face stops the hull
local PRESSED: number = 10 -- The sample that presses jump, past the walk's last step
local REST: number = 5 -- Commands run past the mantle's own
local LAG: number = 2 -- Commands the server's state trails the newest by
local DEPTH: number = 2 -- The queue depth each OwnerState gives, inside the band

local EXACT: { [string]: number } = { Ground = 0, Air = 0, Swim = 0, Ladder = 0, Rider = 0, Mantle = 0 }

--[[
    Why a walk at one of the course's rows and a mantle onto it went wrong,
    or nil
--]]

local function mantle(Course: any, row: any): string?
	local rig: any = Harness.new({
		parts = Course.parts,
		spawn = vector.create(Course.approach - BACK, Course.resting, row.center.z),
		tolerances = EXACT,
	})

	-- Ahead at the ledge until the press, then nothing, the game's fields at rest
	rig.input = function (command: any, sample: number)
		command.yaw = Course.east
		command.forward = sample < PRESSED and 1 or 0
		command.jump = sample == PRESSED
		command.fields.slot = 0
		command.fields.shots = {}
	end

	rig.spawn()

	local server: any = nil
	local mantled: number = 0 -- Commands that left the server's body on the mantle's path

	for frame: number = 1, PRESSED + Course.ticks + REST + LAG do
		rig.frames(1)

		local through: number = frame - LAG
		if through >= 1 then
			server = rig.twin(through)
			if server.mode == "Mantle" then
				mantled += 1
			end

			rig.Predict.receive(rig.owner(server, DEPTH))
			if #rig.corrections > 0 then
				return `the server's state for command {through}, in {server.mode}, raised a correction`
			end
		end
	end

	-- The path's last tick stands the body on the top, so one command fewer than its ticks ends on it
	return Course.is("the commands that ended on the path", mantled, Course.ticks - 1)
		or Course.is("the mode at the end", server.mode, "Ground")
		or Course.is("the posture at the end", server.posture, "Stand")
		or Course.near("y", server.position.y, Course.top(row) + rig.Constants.SKIN)
		or Course.near("x", server.position.x, Course.approach + Course.over)
end

return function (): (boolean, string | nil)
	local Course: any = Environment.load(COURSE)

	for _, row: any in { Course.rows.plain, Course.rows.exact } do
		local failure: string? = mantle(Course, row)
		if failure then
			return false, `At the {row.name} ledge {failure}`
		end
	end

	return true, nil
end
