--[[
    A live server hull prevents placement, a close request, and completion
    if the body entered during closing. No delayed retry can install it.
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Harness = require("../../Fixtures/DevServer/Harness")
local Rig = require("../../Fixtures/Server/Rig")

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local aperture: any = loaded.require(loaded.game:GetService("ServerScriptService").Server.Aperture)
	local rig: Rig.Rig = Rig.new()
	local server: any = rig:start()
	local bounds: any = {
		cframe = roblox.CFrame.new(0, rig.floor + 3, 0) * roblox.CFrame.Angles(0, math.rad(45), 0),
		size = roblox.Vector3.new(0.25, 6, 4),
	}
	local blocked: boolean = false
	local site: any = aperture.new(server, bounds, function (value: boolean)
		blocked = value
	end)

	local function enter(): any
		local character: any = server:create(rig.mock:addBot("InDoor"), rig:at(0, 0))
		rig:tick(3)
		return character
	end

	local builder: any = enter()
	assert(not aperture.place(site) and not blocked and site.revision == 0)
	builder:destroy()
	local door: any = assert(aperture.place(site))
	assert(blocked and aperture.open(door, 1, true))
	local walker: any = enter()
	assert(not aperture.close(door, 2, true) and not blocked)
	walker:destroy()
	local closing: any = assert(aperture.close(door, 3, true))
	local late: any = enter()
	assert(not aperture.fullyClosed(door, closing) and not blocked and site.revision == 2)
	late:destroy()
	assert(not aperture.fullyClosed(door, closing) and not blocked)
	assert(aperture.fullyClosed(door, assert(aperture.close(door, 4, true))))
	assert(blocked and site.revision == 3)

	return true, nil
end
