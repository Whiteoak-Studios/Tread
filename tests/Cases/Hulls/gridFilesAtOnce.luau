--[[
    A hull grid made on a world that already lists bodies files them as it
    is made, so a hull test before any new list finds them
--]]

--!strict
local Environment = require("../../Environment")

local HULLS: string = "src/Step/Hulls.luau"
local SCENE: string = "tests/Fixtures/Step/Scene.luau"
local CASTS: string = "tests/Fixtures/Step/Collision.luau"

return function (): (boolean, string | nil)
	local Hulls: any = Environment.load(HULLS)
	local Scene: any = Environment.load(SCENE)

	-- A second body a radius into the first one's hull, both listed before the grid is made
	local state: any = Scene.state(vector.zero, true)
	local other: any = Scene.state(vector.create(Scene.settings.radius, 0, 0), true)
	local world: any = Scene.world(Environment.load(CASTS)({}), { state, other })
	Hulls.createGrid(world)

	if not Hulls.block(state, world) then
		return false, "Hulls.block missed a hull the world listed before its grid was made"
	end

	return true, nil
end
