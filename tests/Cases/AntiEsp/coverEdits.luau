--[[
    Stationary directed pairs, same-tick wall and terrain edits, conservative
    footprints, optional memory and authorization changes inside a hold.
--]]

--!strict
local roblox: any = require("@lune/roblox")
local Environment = require("../../Environment")

local function box(x: number, z: number): any
	return { cframe = roblox.CFrame.new(x, 3, z), size = roblox.Vector3.new(1, 8, 8) }
end

local function check(memory: boolean)
	local Harness: any = Environment.load("tests/Fixtures/AntiEsp/Harness.luau")
	local anti: any = Harness.AntiEsp
	local h: any = Harness.new()
	if memory then
		anti.useMemory(true)
	end

	local a: number, west: any = h:player("West", vector.create(-200, 0, 0))
	local b: number, east: any = h:player("East", vector.create(200, 0, 0))
	local lying: number = h:body("Sleeper", vector.create(200, 0, 3))
	local function ask(hidden: boolean)
		assert(anti.isHidden(west, b) == hidden)
		assert(anti.isHidden(east, a) == hidden)
		assert(anti.isHidden(west, lying) == hidden)
	end

	h.wall = Harness.solid
	ask(true)
	h:slice(0)
	ask(true)
	local wall: any = box(0, 0)
	local away: any = box(0, 400)
	local start: number = anti.revision()
	for _, invalid: any in { false, {}, { cframe = wall.cframe, size = roblox.Vector3.zero } } do
		assert(not pcall(anti.occlusionChanged, invalid, wall))
	end
	assert(anti.revision() == start)
	anti.occlusionChanged(nil, away)
	h:slice(0)
	ask(true)
	assert(#h.rays == 3, "Only the sleeper takes the conservative fallback away from these corridors")

	anti.hold()
	local rev: number = anti.revision()
	anti.occlusionChanged(away, wall)
	anti.occlusionChanged(wall, wall)
	anti.occlusionChanged(wall, nil)
	assert(anti.revision() == rev + 3)
	h.wall = Harness.open
	ask(true)
	anti.release()
	h:slice(0, 0)
	assert(#h.rays == 0)
	ask(true)
	h:slice(0)
	ask(false)
	assert(#h.rays == 3, "Both stationary enemies and the sleeper need a fresh ray")
	h.wall = Harness.solid
	anti.occlusionChanged(nil, wall)
	h:slice(0.01)
	assert(#h.rays == 15 and anti.reason(west.key, b) == "Hold")
	anti.occlusionChanged(nil, nil)
	h:slice(2.1)
	ask(true)
	assert(#h.rays == 15)

	-- Each footprint of a move alone intersects, once as the old box and once as the new one.
	for _, move: { any } in { { wall, away }, { away, wall }, { wall, wall } } do
		anti.occlusionChanged(move[1], move[2])
		h:slice(2.1)
		ask(true)
		assert(#h.rays == 15)
	end

	anti.hold()
	rev = anti.revision()
	anti.setTeam(b, 7)
	anti.setTeam(b, nil)
	anti.moved(a)
	assert(anti.revision() == rev + 2)
	anti.release()
end

return function (): (boolean, string?)
	check(false)
	check(true)
	return true, nil
end
