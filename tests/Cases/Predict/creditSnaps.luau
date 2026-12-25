--[[
    At 30/20 a backward snap can start between sends with a fresh command
    still waiting. The held ticks drain that command then send acks alone.
    Numbers skipped on a forward snap earn no credit
--]]

--!strict
local Cadence = require("../../Trials/Cadence")

local SIMULATION: number = 30
local RELAY: number = 20
local FULL: number = 5
local MIDDLE: number = 2
local LOW: number = 1
local EMPTY: number = 0

return function (): (boolean, string | nil)
	local held: any = Cadence.new(SIMULATION, RELAY)
	held.spawn(0)
	held.frames(6)
	held.ack(4, MIDDLE)
	held.frames(7)

	-- At tick 13, a lead of 8 holds 6 ticks before sampling again
	held.ack(5, FULL)
	held.frames(6)
	local moves: any = held.moves
	if held.samples ~= 13 or #moves ~= 12 then
		return false, `The hold ended at sample {held.samples} and Move {#moves}`
	elseif moves[9].newest ~= 13 or moves[9].count ~= 3 then
		return false, "The hold lost the command made since the preceding Move"
	end

	for index: number = 10, 12 do
		if moves[index].newest ~= 0 or moves[index].count ~= 0 then
			return false, `Held Move {index} still carried commands`
		end
	end

	held.frames(1)
	if #moves ~= 13 or moves[13].newest ~= 14 or moves[13].count ~= 3 then
		return false, "Tick 20 did not resume with commands 14, 13 and 12"
	end

	-- A round trip of 3 at tick 6, then an empty queue at the newest command, skips 5 numbers
	local skipped: any = Cadence.new(SIMULATION, RELAY)
	skipped.spawn(0)
	skipped.frames(6)
	skipped.ack(2, LOW)
	skipped.frames(2)
	skipped.ack(8, EMPTY)
	skipped.frames(1)
	moves = skipped.moves
	if #moves ~= 6 or moves[6].newest ~= 14 or moves[6].count ~= 1 then
		return false, "Tick 9 did not send command 14 alone after the skip"
	end

	skipped.frames(2)
	if #moves ~= 7 or moves[7].newest ~= 16 or moves[7].count ~= 3 then
		return false, "Tick 11 did not send only commands past the skip"
	end

	return true, nil
end
