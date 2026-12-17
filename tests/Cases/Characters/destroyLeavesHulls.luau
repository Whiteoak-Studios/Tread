--[[
    A destroyed character's and NPC's hulls leave the server's world: a box
    over each body overlaps its hull while it lives, and overlaps nothing
    once its handle is destroyed
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Rig = require("../../Fixtures/Server/Rig")

local TICKS: number = 10
local NPC_AT: number = 10 -- Studs along X the NPC stands from the character, so each box meets one hull

return function (): (boolean, string | nil)
	local rig: Rig.Rig = Rig.new()
	local server: any = rig:start()
	local character: any = server:create(rig.mock:addBot("Bot"), rig:at(0, 0))
	local npc: any = server:createNpc(roblox.CFrame.new(NPC_AT, rig.floor, 0))

	rig:tick(TICKS)

	local floor: number = rig.floor
	local size: any = roblox.Vector3.new(1, 4, 1)
	local overCharacter: any = roblox.CFrame.new(0, floor + 2, 0)
	local overNpc: any = roblox.CFrame.new(NPC_AT, floor + 2, 0)

	if not server:overlaps(overCharacter, size) or not server:overlaps(overNpc, size) then
		return false, "A box over a live body did not overlap its hull"
	end

	npc:destroy()
	if server:overlaps(overNpc, size) then
		return false, "A box over a destroyed NPC still overlapped its hull"
	end

	character:destroy()
	if server:overlaps(overCharacter, size) then
		return false, "A box over a destroyed character still overlapped its hull"
	end

	return true, nil
end
