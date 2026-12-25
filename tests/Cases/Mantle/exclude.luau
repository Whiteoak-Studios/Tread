--[[
    Excluded surfaces stop a ledge search at the first refused hit. Both
    realms still jump and collide with the face, and an unlisted surface
    stays open to the same press
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Environment = require("../../Environment")

local COURSE: string = "tests/Fixtures/Step/Course.luau"
local MANTLE: string = "src/Step/Mantle.luau"

type Trial = {
	label: string,
	exclude: { any }?,
	face: any?,
	lip: any?,
	landing: any?,
	stop: number?, -- How many sweeps before a refusal, nil for a mantle
}

return function (): (boolean, string | nil)
	local Course: any = Environment.load(COURSE)
	local Mantle: any = Environment.load(MANTLE)
	local terrain: any = roblox.Instance.new("DataModel"):GetService("Workspace").Terrain
	local folder: any = roblox.Instance.new("Folder")
	local model: any = roblox.Instance.new("Model")
	local mesh: any = roblox.Instance.new("MeshPart")
	local other: any = roblox.Instance.new("MeshPart")
	model.Parent = folder
	mesh.Parent = model

	local roots: { any } = { terrain, folder }
	local trials: { Trial } = {
		{ label = "no exclusions", face = terrain },
		{ label = "empty list", exclude = {}, face = mesh },
		{ label = "unrelated part with the same name", exclude = roots, face = other },
		{ label = "unnamed hits", exclude = roots },
		{ label = "native terrain", exclude = roots, face = terrain, stop = 1 },
		{ label = "a heightfield naming its root", exclude = roots, face = folder, stop = 1 },
		{ label = "a listed part", exclude = { mesh }, face = mesh, stop = 1 },
		{ label = "a model's child", exclude = { model }, face = mesh, stop = 1 },
		{ label = "a nested lip", exclude = roots, face = other, lip = mesh, stop = 2 },
		{ label = "a nested landing", exclude = roots, face = other, lip = other, landing = mesh, stop = 3 },
	}

	local at: vector = vector.create(Course.approach, Course.resting, Course.rows.plain.center.z)
	for _, trial: Trial in trials do
		for _, server: boolean in { true, false } do
			local world: any = Course.world()
			world.isServer = server
			world.settings = table.clone(world.settings)
			world.settings.mantleExclude = trial.exclude

			-- The course reuses one hit. The two top probes descend on opposite sides of the face
			local sweeps: number = 0
			local sweep: any = world.collision.sweep
			world.collision.sweep = function (center: vector, size: vector, direction: vector): any
				sweeps += 1
				local hit: any = sweep(center, size, direction)
				if hit then
					if direction.y == 0 then
						hit.instance = trial.face
					elseif center.x < Course.face then
						hit.instance = trial.lip
					else
						hit.instance = trial.landing
					end
				end

				return hit
			end

			local body: any = Course.state(at, true)
			body.facing = Course.east
			local point: vector? = Mantle.ending(body, world)
			local label: string = `{trial.label} on the {server and "server" or "client"}`
			if (point == nil) ~= (trial.stop ~= nil) then
				return false, `The prompt for {label} gave {point}`
			elseif trial.stop and sweeps ~= trial.stop then
				return false, `The search for {label} made {sweeps} sweeps instead of {trial.stop}`
			end

			local order: any = Course.command()
			order.yaw = Course.east
			order.forward = 1
			order.jump, order.pressed.jump = true, true
			Course.advance(body, world, order, 1)
			if trial.stop then
				if body.mode ~= "Air" or body.jumps ~= 1 then
					return false, `A press at {label} gave {body.mode} and {body.jumps} jumps`
				elseif body.position.x + world.settings.radius > Course.face then
					return false, `A jump into {label} passed through the face`
				end
			elseif body.mode ~= "Mantle" then
				return false, `A press at {label} gave {body.mode} instead of a mantle`
			end
		end
	end

	return true, nil
end
