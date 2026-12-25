--[[
    A long stall earns credit only up to the debt cap. The fraction and
    pending command left at reset belong to neither the next body nor
    a fresh connection
--]]

--!strict
local Cadence = require("../../Trials/Cadence")

local SIMULATION: number = 30
local RELAY: number = 20
local STALL: number = 10 -- Seconds
local REBORN: number = 900

return function (): (boolean, string | nil)
	local rig: any = Cadence.new(SIMULATION, RELAY)
	rig.spawn(0)
	rig.frames(1)
	rig.frames(1, STALL)
	if rig.samples ~= 9 or #rig.moves ~= 6 then
		return false, `The stall reached sample {rig.samples} and Move {#rig.moves}`
	end

	rig.frames(1)
	rig.Predict.reset()
	rig.frames(5)
	if rig.samples ~= 10 or #rig.moves ~= 6 then
		return false, "The stall left extra ticks or the ended body kept sending"
	end

	rig.spawn(REBORN)
	rig.frames(1)
	if #rig.moves ~= 6 then
		return false, "The new body kept the previous body's credit"
	end

	rig.frames(2)
	local moves: any = rig.moves
	if #moves ~= 8 or moves[7].newest ~= REBORN + 2 or moves[7].count ~= 2 or moves[8].count ~= 3 then
		return false, "Moves after reset did not start on ticks 2 and 3 with the new body's commands alone"
	end

	rig.frames(1)
	local nextLink: any = Cadence.new(SIMULATION, RELAY)
	nextLink.frames(3)
	nextLink.spawn(0)
	nextLink.frames(1)
	if nextLink.samples ~= 1 or #nextLink.moves ~= 0 then
		return false, "A fresh connection started with a pending Move"
	end

	nextLink.frames(1)
	if #nextLink.moves ~= 1 or nextLink.moves[1].newest ~= 2 or nextLink.moves[1].count ~= 2 then
		return false, "A fresh connection did not restart its command numbers and pace together"
	end

	return true, nil
end
