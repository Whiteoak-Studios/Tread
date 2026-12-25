--[[
    A delayed hide and movement behind a teleport cannot undo the newer
    reveal. Two changed records in one block name different baselines.
    Test the real block reader, decoder, acknowledgment and interpolation.
--]]

--!strict
local Changes = require("../../Fixtures/Interpolate/Changes")
local Viewer = require("../../Fixtures/Interpolate/Viewer")

local MOVED: number = 3
local STEADY: number = 8
local LIFE: number = 1

return function (): (boolean, string?)
	local viewer = Viewer.new()
	local interpolate: any = viewer.Interpolate
	local moved = { slot = MOVED, generation = LIFE, kind = "Player" }
	local steady = { slot = STEADY, generation = LIFE, kind = "Player" }
	viewer.announce(MOVED, LIFE, "A")
	viewer.announce(STEADY, LIFE, "A")

	local function record(slot: number, x: number, epoch: number): buffer
		return Changes.record({
			slot = slot,
			generation = LIFE,
			position = vector.create(x, 0, 0),
			word = viewer.word({ epoch = epoch }),
		})
	end

	local old: buffer = record(MOVED, 10, 0)
	local other: buffer = record(STEADY, 20, 0)
	local arrival: buffer = record(MOVED, 100, 1)
	interpolate.receive(Changes.block({
		sequence = 1,
		tick = 10,
		reveals = { moved, steady },
		records = { old, other },
	}))
	interpolate.receive(Changes.block({
		sequence = 4,
		tick = 13,
		reveals = { moved },
		records = { arrival },
	}))
	interpolate.receive(Changes.block({
		sequence = 3,
		tick = 12,
		hides = { { slot = MOVED, generation = LIFE, culled = true } },
	}))
	interpolate.receive(Changes.block({
		sequence = 2,
		tick = 11,
		changes = { Changes.change(record(MOVED, 11, 0), old, 1) },
	}))
	interpolate.receive(Changes.block({
		sequence = 5,
		tick = 14,
		changes = {
			Changes.change(record(MOVED, 101, 1), arrival, 1),
			Changes.change(record(STEADY, 24, 0), other, 4),
		},
	}))

	local newest: number, mask: number = interpolate.received()
	if newest ~= 5 or mask ~= 15 then
		return false, `Missing valid reordered receipt, got {newest} with {mask}`
	end

	interpolate.frame(0)
	for _ = 1, 8 do
		local time: number = interpolate.renderTime()
		local drawn: boolean, state: any = viewer.pose(MOVED)
		local visible: boolean, independent: any = viewer.pose(STEADY)
		if not drawn or #viewer.hides ~= 0 then
			return false, "A delayed hide ended the newer stretch"
		elseif time < 13 and (state.position.x ~= 10 or state.velocity ~= vector.zero) then
			return false, "A reordered change or interpolation crossed a teleport"
		elseif time >= 13 and (state.epoch ~= 1 or state.position.x ~= 100 + time - 13) then
			return false, "The new life used an earlier epoch's base"
		elseif not visible or independent.position.x ~= time + 10 then
			return false, "The other slot's change lost its independent baseline"
		end
		interpolate.frame(0.025)
	end

	return true, nil
end
