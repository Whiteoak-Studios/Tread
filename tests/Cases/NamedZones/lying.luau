--[[
    Named lying shapes follow a sleeper's drop, stay in its seeded
    history at wake and give way to standing shapes afterwards.
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Harness = require("../../Fixtures/DevShared/Harness")
local Rig = require("../../Fixtures/Server/Rig")
local ZoneReads = require("../../Trials/ZoneReads")
local Zones = require("../../Trials/Zones")

local X: number = 6 -- Studs from the origin
local DROP: number = 10
local MOVE: number = 1 -- Tick after the move
local LAND: number = 20 -- Ticks from boot, past the fall
local STAND: number = 4 -- Ticks after wake
local CLOSE: number = 0.0002 -- World-space rounding at the fixture's floor

local function check(sample: any, posture: string, hits: any)
	assert(sample and sample.posture == posture, `Expected {posture}`)
	for name: string, shape: any in hits[posture].zones do
		local got: any = sample.zones[name]
		local placed: any =
			{ from = shape.from + sample.position, to = shape.to + sample.position, radius = shape.radius }
		assert(ZoneReads.gap(got, placed) < CLOSE, `Stale {name} at {sample.position}`)
		assert(ZoneReads.margin(sample.body, got.from, got.radius) > 0, `Clipped {name} start`)
		assert(ZoneReads.margin(sample.body, got.to, got.radius) > 0, `Clipped {name} end`)
	end
end

return function (): (boolean, string?)
	local control: any = Harness.load().shared.hitShapes
	for _, allowance: number in { Zones.narrow, Zones.wide } do
		local hits: any = Zones.new(roblox.Vector3, control, allowance)
		local rig: Rig.Rig = Rig.new(function (shared: any)
			shared.hitShapes = hits
		end)
		local server: any = rig:start()
		local high: any = roblox.CFrame.new(X, rig.floor + DROP, 0)
		local sleeper: any = server:createSleeper(high, {})
		check(server:sampleAt(sleeper, 0), "Downed", hits)
		local low: any = rig:at(X, 0)
		sleeper:moveTo(low)
		rig:tick(MOVE)
		local falling: any = server:sampleAt(sleeper, MOVE + 0.5)
		if not (falling.position.Y < high.Position.Y and falling.position.Y > low.Position.Y) then
			return false, "The sleeper never fell"
		end
		check(falling, "Downed", hits)

		rig:tick(LAND - MOVE)
		check(server:sampleAt(sleeper, LAND), "Downed", hits)
		local woken: any = sleeper:wake(rig.mock:addBot("Woken"))
		check(server:sampleAt(woken, LAND), "Downed", hits)
		rig:tick(STAND)
		check(server:sampleAt(woken, LAND + STAND), "Stand", hits)
		if server:sampleAt(sleeper, LAND) then
			return false, "A sleeper that woke kept its public samples"
		end
	end

	return true, nil
end
