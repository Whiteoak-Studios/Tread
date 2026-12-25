--[[
    character:getState reads a setMode at once: two changes of mode inside
    one tick, each read right after it, give the new mode each time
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
	if character:getState().moveMode ~= "Walk" then
		return false, `A new character's state reads {character:getState().moveMode}, not Walk`
	end

	character:setMode("Noclip")
	local first: string = character:getState().moveMode
	character:setMode("Parked")
	local second: string = character:getState().moveMode

	if first ~= "Noclip" then
		return false, `Right after setMode("Noclip") the state read {first}`
	elseif second ~= "Parked" then
		return false, `Right after setMode("Parked") in the same tick the state read {second}`
	end

	return true, nil
end
