--[[
    Neither a failure on the second ray nor a yield that looks like a
    clear ray can settle a pair. The relay and its workers agree at the
    timeout boundary, and a sleeper never fails open
--]]

--!strict
local Environment = require("../../Environment")

local HARNESS: string = "tests/Fixtures/AntiEsp/Harness.luau"
local HEIGHTFIELD: string = "src/Server/AntiEsp/Heightfield.luau"
local BITS: number = 8
local TARGET: vector = vector.create(10, 0, 0)

local function exercise(memory: boolean, kind: string)
	local Harness: any = Environment.load(HARNESS)
	local anti: any = Harness.AntiEsp
	local count: number = 0
	local resumed: boolean = false
	local rig: any = Harness.new(function (_: any, settings: any)
		settings.antiEsp.terrainBlocked = function (): any
			count += 1
			if count == 1 then
				return true
			elseif count == 2 then
				coroutine.yield(false)
				resumed = true
				return false
			elseif count == 3 then
				error("Missing tile")
			elseif count == 4 then
				return nil
			elseif count == 5 then
				return "false"
			elseif count == 6 then
				return 0
			end

			return true
		end
	end, Harness.clock().read)
	anti.useMemory(memory)

	local _, viewer: any = rig:player("A", vector.zero)
	local target: number = rig:body(kind, TARGET)
	assert(anti.isHidden(viewer, target))
	for _, now: number in { 0, 0.05, 0.1, 0.15, 0.151 } do
		rig:slice(now)
		local shown: buffer = anti.answers({ viewer }).visible
		local bit: number = bit32.lshift(1, target % BITS)
		local worker: boolean = bit32.btest(buffer.readu8(shown, target // BITS), bit)
		local expired: boolean = kind == "Player" and now > rig.server.antiEsp.failOpen
		assert(worker == expired and anti.isHidden(viewer, target) ~= expired)
		assert(anti.reason(viewer.key, target) == (expired and "FailOpen" or "Untested"))
		assert(anti.counts() == 0 and #rig.rays == 0 and not resumed)
	end
	local calls: number, hits: number, failures: number = anti.terrain()
	assert(calls == 6 and count == calls and hits == 1 and failures == 5)
	assert(anti.rays() == 0)

	rig:slice(0.2)
	local tests: number, hidden: number, opens: number = anti.counts()
	assert(tests == 1 and hidden == 1 and opens == (kind == "Player" and 1 or 0))
	assert(anti.isHidden(viewer, target) and anti.reason(viewer.key, target) == "Hidden")
	assert(anti.terrain() == (kind == "Player" and 6 or 3))
end

return function (): (boolean, string?)
	local Heightfield: any = Environment.load(HEIGHTFIELD)
	local calls: number = 0
	local query: any = Heightfield.new(function (): boolean
		calls += 1
		return false
	end)
	local huge: vector = vector.create(3e38, 0, 0)
	assert(query(vector.create(0 / 0, 0, 0), vector.zero) == nil)
	assert(query(vector.zero, vector.create(0, 0, math.huge)) == nil)
	assert(query(huge, huge) == nil and calls == 0)
	assert(query(vector.zero, vector.zero) == false and calls == 1)

	for _, memory: boolean in { false, true } do
		exercise(memory, "Player")
		exercise(memory, "Sleeper")
	end

	return true, nil
end
