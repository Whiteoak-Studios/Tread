--[[
    character:getState reads a setDowned at once: down and back up inside
    one tick, each read right after it, give Downed and then Crouch
--]]

--!strict
local Rig = require("../../Fixtures/Server/Rig")

local TICKS: number = 3

return function (): (boolean, string | nil)
	local rig: Rig.Rig = Rig.new()
	local server: any = rig:start()
	local character: any = server:create(rig.mock:addBot("Bot"), rig:at(0, 0))
	rig:tick(TICKS)

	-- Filled once this tick, so the reads below must refill from the change alone
	if character:getState().posture ~= "Stand" then
		return false, `A new character's state reads {character:getState().posture}, not Stand`
	end

	character:setDowned(true)
	local first: string = character:getState().posture
	character:setDowned(false)
	local second: string = character:getState().posture

	if first ~= "Downed" then
		return false, `Right after setDowned(true) the state read {first}`
	elseif second ~= "Crouch" then
		return false, `Right after setDowned(false) in the same tick the state read {second}, not Crouch`
	end

	return true, nil
end
