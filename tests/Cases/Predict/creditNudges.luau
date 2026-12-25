--[[
    A clock nudge changes the number of simulated ticks per frame.
    Every Move is due on the same simulation tick either way
--]]

--!strict
local Cadence = require("../../Trials/Cadence")

local SIMULATION: number = 30
local RELAY: number = 20
local FRAMES: number = 75
local HIGH: number = 4
local MIDDLE: number = 2
local EMPTY: number = 0

return function (): (boolean, string | nil)
	local slow: any = Cadence.new(SIMULATION, RELAY)
	local fast: any = Cadence.new(SIMULATION, RELAY)
	slow.spawn(0)
	fast.spawn(0)

	-- The lead is 4 on one link. On the other the first ack shows no trip and the next shows a lead of 0
	slow.frames(8)
	slow.ack(3, HIGH)
	fast.frames(6)
	fast.ack(4, MIDDLE)
	fast.ack(6, EMPTY)

	for frame: number = 1, FRAMES do
		for _, rig: any in { slow, fast } do
			rig.frames(1)
			local due: number = math.floor(rig.samples * RELAY / SIMULATION)
			if #rig.moves ~= due then
				return false, `Frame {frame} had {rig.samples} ticks and {#rig.moves} Moves, expected {due}`
			end
		end
	end

	if slow.samples - 8 ~= 73 or fast.samples - 6 ~= 76 then
		return false, `Expected nudges of 2% both ways, saw {slow.samples - 8} and {fast.samples - 6} ticks`
	end

	return true, nil
end
