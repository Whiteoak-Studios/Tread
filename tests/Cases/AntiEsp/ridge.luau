--[[
    The empty native list sees across a synthetic ridge. The same eyes
    and aims on the custom route must agree with clipping the segment
    to three half spaces, including grazing hits
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Environment = require("../../Environment")
local Ridge = require("../../Fixtures/AntiEsp/Ridge")

local HARNESS: string = "tests/Fixtures/AntiEsp/Harness.luau"
local FLOOR: number = 1000
local GAP: number = 8
local SIDE: number = 6
local RAYS: number = 6
local V: any = roblox.Vector3.new

-- Intersect the intervals where y + 2x <= 1008, y - 2x <= 1008 and z <= 4
local function truth(a: any, d: any): boolean
	local low: number = 0
	local high: number = 1

	for _, plane: { number } in
		{
			{ 1008 - a.Y - 2 * a.X, d.Y + 2 * d.X },
			{ 1008 - a.Y + 2 * a.X, d.Y - 2 * d.X },
			{ 4 - a.Z, d.Z },
		}
	do
		local room: number, rate: number = plane[1], plane[2]
		if rate > 0 then
			high = math.min(high, room / rate)
		elseif rate < 0 then
			low = math.max(low, room / rate)
		elseif room < 0 then
			return false
		end
	end

	return low <= high
end

local function across(z: number, custom: boolean): (boolean, any, any)
	local Harness: any = Environment.load(HARNESS)
	local anti: any = Harness.AntiEsp
	local origins: { any }, directions: { any } = {}, {}
	local rig: any = Harness.new(function (_: any, server: any)
		server.antiEsp.include = {}
		if custom then
			server.antiEsp.terrainBlocked = function (a: any, d: any): boolean
				table.insert(origins, a)
				table.insert(directions, d)
				return Ridge.blocked(a, d)
			end
		end
	end, Harness.clock().read)

	local _, viewer: any = rig:player("West", vector.create(-SIDE, FLOOR, z))
	local target: number = rig:body("Player", vector.create(SIDE, FLOOR, z))
	assert(anti.isHidden(viewer, target))
	rig:slice(0)
	local hidden: boolean = anti.isHidden(viewer, target)

	if not custom then
		local ray: any = rig.rays[1]
		return hidden, V(ray.origin.x, ray.origin.y, ray.origin.z), V(ray.direction.x, ray.direction.y, ray.direction.z)
	end

	local calls: number, hits: number, failures: number = anti.terrain()
	assert(failures == 0 and calls == #origins and hits == (z == GAP and 0 or RAYS))
	assert(anti.reason(viewer.key, target) == (z == GAP and "Clear" or "Hidden"))
	for index: number, a: any in origins do
		assert(truth(a, directions[index]) == (z ~= GAP))
	end

	assert(#origins == (z == GAP and 1 or RAYS))
	assert(#rig.rays == (z == GAP and 1 or 0))

	return hidden, origins[1], directions[1]
end

return function (): (boolean, string | nil)
	for _, row: { any } in
		{
			{ V(-6, 1004, 0), V(6, 1004, 0), true },
			{ V(-6, 1008, 0), V(6, 1008, 0), true },
			{ V(-6, 1008.001, 0), V(6, 1008.001, 0), false },
			{ V(-6, 1007.999, 0), V(6, 1007.999, 0), true },
			{ V(-6, 1004, 8), V(6, 1004, 8), false },
			{ V(-6, 1004, 0), V(-2, 1004, 0), true },
			{ V(-6, 1004, 0), V(-2.001, 1004, 0), false },
			{ V(0, 1008, 4), V(0, 1008, 4), true },
			{ V(0, 1009, 0), V(0, 1009, 0), false },
			{ V(0, 1002, 0), V(0, 1002, 0), true },
			{ V(0, 1010, 0), V(0, 1002, 0), true },
			{ V(-5, 1002, -1), V(1, 1002, 8), true },
		}
	do
		for index: number = 1, 2 do
			local a: any = row[index]
			local d: any = row[3 - index] - a
			if truth(a, d) ~= row[3] or Ridge.blocked(a, d) ~= row[3] then
				return false, `Wrong contact for {a} along {d}`
			end
		end
	end

	for _, z: number in { 0, GAP } do
		local native: boolean, a: any, d: any = across(z, false)
		local expected: boolean = truth(a, d)
		assert(not native and expected == (z ~= GAP))
		local hidden: boolean, start: any, delta: any = across(z, true)
		if hidden ~= expected or start ~= a or delta ~= d then
			return false, `With {a} along {d}, native hidden {native}, terrain hidden {hidden}, expected {expected}`
		end
	end

	return true, nil
end
