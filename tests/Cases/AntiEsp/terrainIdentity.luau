--[[
    Verdict memory keeps the actual native Block, never a heightfield.
    Count each provider call, engine cast, identity lookup and box crossing
    with the native wall present and absent
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Environment = require("../../Environment")

local HARNESS: string = "tests/Fixtures/AntiEsp/Harness.luau"
local TARGET: vector = vector.create(0, 0, -30)
local RAYS: number = 6
local WALL: any = roblox.CFrame.new(0, 3, -15)

local function scene(terrain: boolean, part: boolean)
	local Harness: any = Environment.load(HARNESS)
	local anti: any = Harness.AntiEsp
	local seen: number = 0
	local rig: any = Harness.new(function (_: any, server: any)
		server.antiEsp.terrainBlocked = function (): boolean
			seen += 1
			return terrain
		end
	end, Harness.clock().read)
	anti.useMemory(true)

	if part then
		local folder: any = rig.server.antiEsp.include[1]
		local block: any = roblox.Instance.new("Part")
		block.Size = roblox.Vector3.new(12, 12, 1)
		block.CFrame = WALL
		block.Parent = folder
		rig.wall = Harness.parts(folder)
	end

	local _, viewer: any = rig:player("West", vector.zero)
	local target: number = rig:body("Player", TARGET)
	local hidden: boolean = terrain or part
	local expected: number = hidden and RAYS or 1
	local engine: number = terrain and 0 or expected

	assert(anti.isHidden(viewer, target))
	rig:slice(0)
	assert(anti.isHidden(viewer, target) == hidden)
	local calls: number, hits: number, failures: number = anti.terrain()
	assert(calls == expected and calls == seen and hits == expected - engine and failures == 0)
	assert(#rig.rays == engine and anti.rays() == engine and rig.occluded == (terrain and 0 or 1))

	-- No whole answer can tell whether the provider is ready on the next tick
	if hidden then
		rig:slice(1 / rig.shared.rates.simulation)
		local kept: number, boxes: number = rig:remembered()
		local again: number, stops: number, errors: number = anti.terrain()
		assert(kept == 0 and boxes == engine)
		assert(again == expected - boxes and stops == again and errors == 0)
		assert(seen == calls + again and #rig.rays == 0 and anti.rays() == 0)
		assert(anti.isHidden(viewer, target))
	end
end

return function (): (boolean, string?)
	for _, terrain: boolean in { false, true } do
		for _, part: boolean in { false, true } do
			scene(terrain, part)
		end
	end

	return true, nil
end
