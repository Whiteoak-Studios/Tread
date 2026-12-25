--[[
    onCorrected's callbacks each hear every replay, one that throws stops
    neither the others nor the replay, and the closure each returns
    disconnects it, so it hears no later replay
--]]

--!strict
local Harness = require("../../Fixtures/Predict/Harness")

local FRAMES: number = 4 -- Commands predicted before the first correction
local DEPTH: number = 2
local OFF: vector = vector.create(0, 0, 1) -- How far the server's state is off the prediction, past the tolerance

return function (): (boolean, string | nil)
	local rig: any = Harness.new()
	local heard: number = 0

	rig.Predict.onCorrected(function (_: number, _: boolean)
		error("This correction callback throws on purpose, to show the others still run")
	end)

	local disconnect: () -> () = rig.Predict.onCorrected(function (_: number, _: boolean)
		heard += 1
	end)

	rig.spawn()
	rig.frames(FRAMES)

	local server: any = rig.twin(2)
	server.position += OFF
	rig.Predict.receive(rig.owner(server, DEPTH))
	if heard ~= 1 or #rig.corrections ~= 1 then
		return false, `One replay reached {heard} and {#rig.corrections} callbacks past one that threw, not 1 and 1`
	end

	disconnect()

	local again: any = rig.copy(server)
	rig.step(again, 3, 3)
	again.position += OFF
	rig.Predict.receive(rig.owner(again, DEPTH))
	if heard ~= 1 or #rig.corrections ~= 2 then
		return false, `After its disconnect a callback heard {heard - 1} more replays`
	end

	return true, nil
end
