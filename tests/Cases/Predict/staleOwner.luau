--[[
    An OwnerState no newer than the last read, arriving late or twice,
    changes nothing, however far off the state it carries
--]]

--!strict
local Harness = require("../../Fixtures/Predict/Harness")

local FRAMES: number = 4 -- Commands predicted before the server's states arrive
local NEWER_QUEUE: number = 1 -- The queue behind command 3, with the client at 4
local OLDER_QUEUE: number = 2 -- The queue behind command 2
local OFF: vector = vector.create(5, 0, 0) -- Past any tolerance

return function (): (boolean, string | nil)
	local rig: any = Harness.new()
	rig.spawn()
	rig.frames(FRAMES)

	local older: any = rig.twin(2)
	local newer: any = rig.twin(3)
	rig.Predict.receive(rig.owner(newer, NEWER_QUEUE))

	local drawn: vector = rig.Predict.state().position

	older.position += OFF
	rig.Predict.receive(rig.owner(older, OLDER_QUEUE))
	newer.position += OFF
	rig.Predict.receive(rig.owner(newer, NEWER_QUEUE))

	if #rig.corrections ~= 0 then
		return false, `A late or repeated OwnerState raised {#rig.corrections} corrections`
	elseif rig.Predict.state().position ~= drawn then
		return false, "A late or repeated OwnerState moved the body"
	end

	return true, nil
end
