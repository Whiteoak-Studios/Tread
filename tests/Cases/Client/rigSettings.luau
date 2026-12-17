--[[
    The client's start takes bend, rigFolder and smoothing.turn and hands
    each to the rig pool as the game gave it
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out Instance

local Handle = require("../../Fixtures/Client/Handle")

local BEND: number = 40 -- Degrees
local TURN: number = 83.2 -- The ease's rate a second

return function (): (boolean, string | nil)
	local rig: any = Handle.new({ start = false })
	local folder: any = roblox.Instance.new("Folder")
	rig.client.bend = BEND
	rig.client.rigFolder = folder
	rig.client.smoothing.turn = TURN

	rig.start()

	local settings: any = rig.pool.settings
	if settings.bend ~= BEND then
		return false, `The rig pool was handed a bend of {settings.bend}, not {BEND}`
	elseif settings.rigFolder ~= folder then
		return false, `The rig pool was handed {settings.rigFolder} as its rigFolder, not the folder given`
	elseif settings.smoothing.turn ~= TURN then
		return false, `The rig pool was handed a smoothing.turn of {settings.smoothing.turn}, not {TURN}`
	end

	return true, nil
end
