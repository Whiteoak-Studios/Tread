--[[
    The name and geometry of a trial capsule affect the shared hash. The
    larger allowance spares the torso, broad shape and eye pivot.
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Harness = require("../../Fixtures/DevShared/Harness")
local ZoneReads = require("../../Trials/ZoneReads")
local Zones = require("../../Trials/Zones")

local Vector3: any = roblox.Vector3
local COUNT: number = 15 -- The R15 parts, with the two torso pieces grouped
local PRECISION: number = 1e-9
local UNKNOWN: number = -1

return function (): (boolean, string?)
	local loaded: Harness.Loaded = Harness.load()
	local shared: any = loaded.shared
	local control: any = shared.hitShapes
	local narrow: any = Zones.new(Vector3, control, Zones.narrow)
	local wide: any = Zones.new(Vector3, control, Zones.wide)
	local function hash(hits: any): number
		local settings: any = table.clone(shared)
		settings.hitShapes = hits
		return loaded.Config.hash(settings)
	end

	local original: number = hash(control)
	local trial: number = hash(narrow)
	if trial == original or hash(wide) == original or trial == hash(wide) then
		return false, "A different set of shapes connected under the same shared hash"
	elseif pcall(Zones.new, Vector3, control, UNKNOWN) then
		return false, "A third allowance was taken"
	end

	for _, name in { "Stand", "Crouch", "Downed" } do
		local base: any = control[name]
		local first: any = narrow[name]
		local second: any = wide[name]
		if base.waist ~= first.waist or first.waist ~= second.waist or ZoneReads.gap(first.body, second.body) ~= 0 then
			return false, `Changed eye pivot or inconsistent broad test for {name}`
		elseif first.zones.lowerTorso.to ~= first.zones.chest.from then
			return false, `Torso gap in {name}`
		end

		local count: number = 0
		for zone: string, shape: any in first.zones do
			local other: any = second.zones[zone]
			local torso: boolean = zone == "chest" or zone == "lowerTorso"
			local increase: number = torso and 0 or Zones.wide - Zones.narrow
			if torso and (Zones.group(zone) ~= "torso" or shape.radius ~= base.zones.chest.radius) then
				return false, `Changed {name} torso grouping or width`
			elseif
				shape.from ~= other.from
				or shape.to ~= other.to
				or math.abs(other.radius - shape.radius - increase) > PRECISION
			then
				return false, `Incorrect allowance for {name} {zone}`
			end
			count += 1
		end
		if count ~= COUNT then
			return false, `Missing named capsules in {name}`
		end

		local copy: any = Zones.new(Vector3, control, Zones.narrow)
		local changed: any = copy[name].zones
		changed.other, changed.leftFoot = changed.leftFoot, nil
		if hash(copy) == trial then
			return false, `Renaming a {name} zone did not change the hash`
		end
	end
	if hash(control) ~= original then
		return false, "Trial mutated the original hit shapes"
	end

	return true, nil
end
