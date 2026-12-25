--[[
    A hide for an unannounced life must outlive a straggling reveal of the
    same life, even when Slots arrives between the two blocks. Exercise the
    generation and relay tick wraps together.
--]]

--!strict
local Viewer = require("../../Fixtures/Interpolate/Viewer")

local SLOT: number = 3
local BEFORE: number = 65535
local AFTER: number = 65536

return function (): (boolean, string?)
	for _, order: string in { "hide first", "announce between", "hide last" } do
		local viewer = Viewer.new()
		local interpolate: any = viewer.Interpolate
		viewer.announce(SLOT, 15, "A")

		local function reveal(tick: number, x: number)
			viewer.send({
				tick = tick,
				sequence = if tick == BEFORE then 1 else 3,
				reveals = { { slot = SLOT, generation = 0, kind = "Player" } },
				records = { { slot = SLOT, generation = 0, position = vector.create(x, 0, 0) } },
			})
		end

		if order == "hide last" then
			reveal(BEFORE, 100)
		end
		viewer.send({ tick = AFTER, sequence = 2, hides = { { slot = SLOT, generation = 0, culled = true } } })
		if order == "announce between" then
			viewer.announce(SLOT, 0, "A")
		end
		reveal(BEFORE, 100)
		if order ~= "announce between" then
			viewer.announce(SLOT, 0, "A")
		end
		interpolate.frame(0.3)
		if #viewer.reveals ~= 0 or viewer.pose(SLOT) then
			return false, `{order} let the reveal preceding a held hide draw across the wrap`
		end

		reveal(AFTER + 1, 50)
		interpolate.frame(0.3)
		local drawn: boolean, state: any = viewer.pose(SLOT)
		if #viewer.reveals ~= 1 or not drawn or state.position.x ~= 50 then
			return false, `{order} failed to restore the fresh reveal`
		end
	end

	return true, nil
end
