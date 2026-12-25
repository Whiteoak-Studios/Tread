--[[
    The dev Downed body's broad check preserves the nearest direct strike
    on a head, chest or leg and never awards a hit on the body alone
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Direct = require("../../Fixtures/DevShots/Direct")
local Harness = require("../../Fixtures/DevShared/Harness")
local Mount = require("../../Fixtures/DevShots/Mount")

local Vector3: any = roblox.Vector3
local RIGHT: any = Vector3.new(1, 0, 0)
local LENGTH: number = 8 -- Studs, from X -4 to +4
local CLOSE: number = 1e-5 -- Studs, allowing float32 rounding in the squared distances

type Ray = { z: number, y: number, zone: string?, distance: number?, broadOnly: boolean? }

local RAYS: { Ray } = {
	{ z = -2.6, y = 0.6, zone = "head", distance = 3.510102 },
	{ z = 2.6, y = 0.6, zone = "legs", distance = 3.552786 },
	{ z = -1.5, y = 0.6, zone = "chest", distance = 3.2 },
	{ z = 4, y = 0.6 },

	-- Just inside and outside the head and legs, and just above the chest
	{ z = -2.999, y = 0.6, zone = "head" },
	{ z = -3.001, y = 0.6, broadOnly = true },
	{ z = 2.799, y = 0.6, zone = "legs" },
	{ z = 2.801, y = 0.6, broadOnly = true },
	{ z = -1.5, y = 1.399, zone = "chest" },
	{ z = -1.5, y = 1.405, broadOnly = true },

	-- Overlap of the head's and chest's end spheres, the nearest changing with Z
	{ z = -2.05, y = 0.6, zone = "chest" },
	{ z = -2.3, y = 0.6, zone = "head" },
}

return function (): (boolean, string | nil)
	local hits: any = Harness.load().shared.hitShapes
	local ballistics: any = Mount.new({ hitShapes = hits }).Ballistics
	local down: any = hits.Downed
	local failures: { string } = {}

	for _, ray: Ray in RAYS do
		local origin: any = Vector3.new(-LENGTH / 2, ray.y, ray.z)
		local zone: string?, distance: number, problem: string? = Direct(ballistics, down, origin, RIGHT, LENGTH)
		if problem then
			table.insert(failures, `From {origin}, {problem}`)
		elseif zone ~= ray.zone or (ray.distance and math.abs(distance - ray.distance) > CLOSE) then
			table.insert(failures, `From {origin}, direct {zone} at {distance}, expected {ray.zone} at {ray.distance}`)
		elseif ray.broadOnly and not ballistics.enter(origin, RIGHT, LENGTH, down.body) then
			table.insert(failures, `From {origin}, even the broad capsule was missed`)
		end
	end

	if #failures > 0 then
		return false, table.concat(failures, "\n")
	end

	return true, nil
end
