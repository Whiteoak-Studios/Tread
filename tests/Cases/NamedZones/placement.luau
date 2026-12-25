--[[
    Public samples and shot placement agree on every named zone, even
    during a rider's turn and a change in posture or movement mode.
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Harness = require("../../Fixtures/DevShared/Harness")
local ZoneReads = require("../../Trials/ZoneReads")
local Zones = require("../../Trials/Zones")

local PRECISION: number = 0.0002 -- Studs, after pitch quantization and platform placement
local RIGHT: any = roblox.Vector3.new(1, 0, 0)
local RANGE: number = 12 -- Studs

local function compare(row: ZoneReads.Probe)
	assert(ZoneReads.gap(row.server.body, row.client.body) < PRECISION, "Broad shapes differed")
	local enter: any = row.shots.enter
	for name: string, zone: any in row.server.zones do
		local drawn: any = row.client.zones[name]
		assert(ZoneReads.gap(zone, drawn) < PRECISION, `Incorrect client {name} for {row.mode} {row.posture}`)
		for _, placed: any in { row.server, row.client } do
			local shape: any = placed.zones[name]
			for _, point: any in { shape.from, shape.to } do
				assert(ZoneReads.margin(placed.body, point, shape.radius) > 0, `Clipped {name} in {row.posture}`)
			end
		end
		local ray: any = zone.from - RIGHT * (RANGE / 2)
		local first: string? = Zones.first(enter, row.server, ray, RIGHT, RANGE, false)
		assert(first and Zones.first(enter, row.server, ray, RIGHT, RANGE, true) == first, `Lost a direct {name} ray`)
	end
end

return function (): (boolean, string?)
	local control: any = Harness.load().shared.hitShapes
	local bytes: number = ZoneReads.each(control, compare)
	for _, allowance: number in { Zones.narrow, Zones.wide } do
		if ZoneReads.each(Zones.new(roblox.Vector3, control, allowance), compare) ~= bytes then
			return false, "The named zones changed a history ring's length"
		elseif ZoneReads.each(ZoneReads.attached(control, allowance), compare, true) ~= bytes then
			return false, "Hand placement changed a history ring's length"
		end
	end

	return true, nil
end
