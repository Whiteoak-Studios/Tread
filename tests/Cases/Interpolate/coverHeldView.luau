--[[
    The Spectate message may land between a relay and its slot announcement.
    Purge the earlier view's held data but keep the fresh view's pending
    reveal, look and record if they beat Spectate to the client.
--]]

--!strict
local Game = require("../../Fixtures/Codec/Game")
local Viewer = require("../../Fixtures/Interpolate/Viewer")

local OLD: number = 4
local CURRENT: number = 5
local MIXED: number = 6
local START: number = 20

return function (): (boolean, string?)
	local viewer = Viewer.new()
	local interpolate: any = viewer.Interpolate
	for _, slot: number in { OLD, CURRENT } do
		viewer.send({
			tick = if slot == OLD then START - 1 else START,
			reveals = { { slot = slot, generation = 1, kind = "Player" } },
			looks = { { slot = slot, generation = 1, outfit = Game.high.slot, held = Game.high.held } },
			records = { { slot = slot, generation = 1, position = vector.create(slot, 0, 0) } },
		})
	end
	-- The old item must not inherit the outfit's newer tick. An older
	-- outfit arriving out of order must not replace the new one either.
	viewer.send({
		tick = START - 2,
		looks = { { slot = MIXED, generation = 1, held = Game.high.held } },
	})
	viewer.send({
		tick = START,
		looks = { { slot = MIXED, generation = 1, outfit = Game.high.slot } },
	})
	viewer.send({
		tick = START - 1,
		looks = { { slot = MIXED, generation = 1, outfit = Game.low.slot } },
	})
	interpolate.restart(START)
	viewer.announce(OLD, 1, "A")
	viewer.announce(CURRENT, 1, "A")
	interpolate.frame(0.25)
	if #viewer.reveals ~= 1 or #viewer.dresses ~= 1 or #viewer.holds ~= 1 or viewer.pose(OLD) then
		return false, "A held entry crossed the switch away from its view"
	elseif viewer.reveals[1].slot ~= CURRENT or not viewer.pose(CURRENT) then
		return false, "The switch discarded the current view's reveal"
	elseif interpolate.received() ~= 0 then
		return false, "The old acknowledgment survived the switch"
	end

	viewer.announce(MIXED, 1, "A")
	local _, outfit, held = interpolate.occupant(MIXED)
	if held or outfit.chest ~= Game.high.slot.chest or #viewer.holds ~= 1 then
		return false, "A held look part used the wrong tick across a switch"
	end

	return true, nil
end
