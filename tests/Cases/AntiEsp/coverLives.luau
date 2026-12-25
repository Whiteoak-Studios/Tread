-- An old clear answer belongs to both local lifetimes even when the wire generation wraps.

--!strict
local Environment = require("../../Environment")
local RidgeRelay = require("../../Fixtures/AntiEsp/RidgeRelay")

return function (): (boolean, string?)
	local Harness: any = Environment.load("tests/Fixtures/AntiEsp/Harness.luau")
	local constants: any = Environment.load("src/Constants.luau")
	local h: any = Harness.new()
	local anti: any = Harness.AntiEsp
	local own: number, viewer: any = h:player("A", vector.zero)
	local slot: number = h:body("Player", vector.create(20, 0, 0))

	local function cleared()
		h.wall = Harness.open
		assert(anti.isHidden(viewer, slot))
		h:slice(0)
		assert(not anti.isHidden(viewer, slot))
	end

	local function retired()
		local answers: any = anti.answers({ viewer })
		for _, row: buffer in { answers.visible, answers.quiet } do
			assert(not bit32.btest(buffer.readu8(row, slot // 8), 2 ^ (slot % 8)))
		end
		assert(anti.reason(viewer.key, slot) == "Untested")
		assert(anti.isHidden(viewer, slot))
		h.wall = Harness.solid
		h:slice(0)
		assert(anti.isHidden(viewer, slot))
	end

	cleared()
	local old: number = Harness.Slots.get(slot)
	anti.setTeam(slot, 9)
	anti.hold()
	for _ = 1, constants.GENERATIONS do
		h:reborn(slot)
	end
	anti.release()
	assert(Harness.Slots.get(slot) == old)
	anti.setTeam(own, 9)
	retired()
	-- Re-enlist a viewer under the same key with no intervening tick.
	local s = RidgeRelay.new()
	RidgeRelay.check(s, 0, { reason = "Untested", current = 0, past = 0 })
	RidgeRelay.move(s, 24)
	RidgeRelay.check(s, 0.5, { reason = "Clear", current = 1, past = 1, reveals = 1, z = 24 })
	s.watching:destroy()
	s.watching = s.server:create(s.viewer, s.rig:at(-6, 0))
	RidgeRelay.move(s, 0)
	RidgeRelay.check(s, 0.55, { reason = "Hidden", current = 0, past = 0, hides = 1 })
	RidgeRelay.check(s, 0.6, { reason = "Hidden", current = 0, past = 0 })
	return true, nil
end
