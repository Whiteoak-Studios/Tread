--[[
    Only zones award strikes. Exact ties use name order on either pass,
    and narrowing a test body deliberately breaks the direct comparison.
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Harness = require("../../Fixtures/DevShared/Harness")
local Mount = require("../../Fixtures/DevShots/Mount")
local Zones = require("../../Trials/Zones")

local Vector3: any = roblox.Vector3
local RAY: any = Vector3.new(0, 0, 1)
local LENGTH: number = 12 -- Studs
local SHORT: number = 0.1 -- Ends before hitting anything
local LIMIT: number = 0.2 -- A narrow body for the failing control

return function (): (boolean, string?)
	local control: any = Harness.load().shared.hitShapes
	local ballistics: any = Mount.new({ hitShapes = control }).Ballistics
	for _, allowance: number in { Zones.narrow, Zones.wide } do
		local stand: any = Zones.new(Vector3, control, allowance).Stand
		local arm: any = stand.zones.leftUpperArm
		local ray: any = arm.from - RAY * (LENGTH / 2)
		local waist: any = stand.zones.lowerTorso.to
		for _, broad: boolean in { false, true } do
			local name: string?, distance: number = Zones.first(ballistics.enter, stand, waist, RAY, LENGTH, broad)
			if name ~= "chest" or distance ~= 0 then
				return false, "The torso tie at the waist did not pick chest at zero"
			end
			local split: any = { body = stand.body, waist = stand.waist, zones = { z = arm, a = arm } }
			if Zones.first(ballistics.enter, split, ray, RAY, LENGTH, broad) ~= "a" then
				return false, "Coincident arm zones broke an exact tie by iteration order"
			elseif Zones.first(ballistics.enter, stand, ray, RAY, SHORT, broad) ~= nil then
				return false, "The shot passed its end"
			end
		end

		local gap: any = Vector3.new(0, 2, 1.9)
		if
			not ballistics.enter(gap, RAY, LENGTH, stand.body)
			or Zones.first(ballistics.enter, stand, gap, RAY, LENGTH, true)
		then
			return false, "A broad-only overlap changed the hit"
		end
		stand.body.radius = LIMIT
		if
			Zones.first(ballistics.enter, stand, ray, RAY, LENGTH, false) ~= "leftUpperArm"
			or Zones.first(ballistics.enter, stand, ray, RAY, LENGTH, true)
		then
			return false, "The failing control did not expose the clipped arm"
		end
	end

	return true, nil
end
