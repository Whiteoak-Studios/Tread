--[[
    Two stationary enemies with both directions tracked through real Tread
    server ticks. A low wall four studs from the west bot blocks the west
    viewer's high ray but misses the east viewer's. The reference hold stays.
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Harness = require("../../Fixtures/DevServer/Harness")
local Rig = require("../../Fixtures/Server/Rig")

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local aperture: any = loaded.require(loaded.game:GetService("ServerScriptService").Server.Aperture)
	local rig: Rig.Rig = Rig.new(function (_: any, settings: any)
		-- Keep the stationary hidden pair on the timer so a next-tick retest requires the edit
		settings.antiEsp.nearRadius = 1
		settings.antiEsp.whole = true
	end)
	local now: number = 0
	local scope: any = getfenv(rig.Server.start)
	scope.os = {
		clock = function (): number
			return now
		end,
	}

	local server: any = rig:start()
	local anti: any = rig:require(rig.tread.Server.AntiEsp)
	local relay: any = rig:require(rig.tread.Server.Relay)
	local function site(x: number): any
		local box: any = { cframe = roblox.CFrame.new(x, rig.floor + 3, 0), size = roblox.Vector3.new(0.2, 6, 4) }
		local remove: (() -> ())? = nil
		return aperture.new(server, box, function (blocked: boolean)
			if remove then
				remove()
				remove = nil
			end
			if blocked then
				remove = rig:wall(vector.create(x, rig.floor + 3, 0), vector.create(0.2, 6, 4))
			end
		end)
	end

	local a: any = site(0)
	local b: any = site(4)
	local door: any = assert(aperture.place(a))
	local other: any = assert(aperture.place(b))
	local west: any = rig.mock:addBot("West")
	local east: any = rig.mock:addBot("East")
	local left: any = server:create(west, rig:at(-10, 0))
	local right: any = server:create(east, rig:at(10, 0))

	local function check(time: number, forward: string, reverse: string)
		now = time
		rig:tick(1)
		local first: string = anti.reason(west, right._slot)
		local second: string = anti.reason(east, left._slot)
		assert(
			first == forward and second == reverse,
			`At {time} got {first}, {second} instead of {forward}, {reverse}`
		)
		assert(relay.isSent(west, right._slot) == (forward ~= "Hidden"))
		assert(relay.isSent(east, left._slot) == (reverse ~= "Hidden"))
	end

	rig:tick(2)
	check(0.1, "Hidden", "Hidden")
	local revision: number = anti.revision()
	assert(not aperture.open(door, 1, false) and anti.revision() == revision)
	assert(aperture.open(door, 2, true) and anti.revision() == revision + 1)
	check(0.15, "Hidden", "Hidden")
	assert(aperture.open(other, 1, true))
	assert(not relay.isSent(west, right._slot), "Opening a door granted sight before testing the ray")
	check(0.2, "Clear", "Clear")

	local stale: any = assert(aperture.close(door, 3, true))
	assert(aperture.open(door, 4, true))
	local current: any = assert(aperture.close(door, 5, true))
	assert(not aperture.fullyClosed(door, stale) and anti.revision() == revision + 2)
	check(0.25, "Clear", "Clear")
	assert(aperture.fullyClosed(door, current))
	check(0.3, "Hold", "Hold")
	check(1.35, "Hidden", "Hidden")

	local short: any = { cframe = roblox.CFrame.new(-6, rig.floor + 2.25, 0), size = roblox.Vector3.new(0.1, 4.5, 6) }
	local clear: () -> () = rig:wall(vector.create(-6, rig.floor + 2.25, 0), vector.create(0.1, 4.5, 6))
	server:occlusionChanged(nil, short)
	assert(aperture.remove(door))
	check(1.4, "Hidden", "Clear")
	clear()
	server:occlusionChanged(short, nil)
	check(1.45, "Clear", "Clear")

	local replacement: any = assert(aperture.place(a))
	assert(replacement.generation ~= door.generation)
	check(1.5, "Hold", "Hold")
	check(2.55, "Hidden", "Hidden")
	assert(server:stats().antiEspFailOpens == 0)

	return true, nil
end
