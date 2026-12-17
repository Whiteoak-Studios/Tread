--[[
    The client's start takes rigFolder and smoothing.turn and hands each to
    the rig pool as the game gave it, with the shared table's hitShapes.bend
    in the world beside them
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out Instance

local Handle = require("../../Fixtures/Client/Handle")

local BEND: number = 40 -- Degrees
local TURN: number = 83.2 -- The ease's rate a second

return function (): (boolean, string | nil)
	local rig: any = Handle.new({ start = false })
	local folder: any = roblox.Instance.new("Folder")
	rig.shared.hitShapes.bend = BEND
	rig.client.rigFolder = folder
	rig.client.smoothing.turn = TURN

	rig.start()

	local settings: any = rig.pool.settings
	local bend: number? = rig.pool.world.hitShapes.bend
	if bend ~= BEND then
		return false, `The rig pool's world was handed a bend of {bend}, not {BEND}`
	elseif settings.rigFolder ~= folder then
		return false, `The rig pool was handed {settings.rigFolder} as its rigFolder, not the folder given`
	elseif settings.smoothing.turn ~= TURN then
		return false, `The rig pool was handed a smoothing.turn of {settings.smoothing.turn}, not {TURN}`
	end

	return true, nil
end
