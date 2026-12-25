--[[
    Accepted open removes only the logical proxy. Denied and replayed
    commands do not alter geometry or cancel a pending completion.
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local aperture: any = loaded.require(loaded.game:GetService("ServerScriptService").Server.Aperture)
	local blocked: boolean = false
	local edits: number = 0
	local bounds: any = {}
	local server: any = {
		overlaps = function (): boolean
			return false
		end,
		occlusionChanged = function (_: any, old: any, new: any)
			assert(old == (if blocked then nil else bounds), "Incorrect old footprint")
			assert(new == (if blocked then bounds else nil), "The edit preceded the proxy update")
			edits += 1
		end,
	}
	local site: any = aperture.new(server, bounds, function (value: boolean)
		blocked = value
	end)
	local door: any = assert(aperture.place(site))
	assert(blocked and door.state == "Closed" and not aperture.place(site))
	assert(not aperture.open(door, 1, false) and not aperture.open(door, 1, true))
	assert(blocked and edits == 1)
	assert(aperture.open(door, 2, true) and not aperture.open(door, 2, true))
	assert(not blocked and edits == 2)
	assert(not aperture.close(door, 3, false))
	local cancelled: any = assert(aperture.close(door, 4, true))
	assert(not aperture.close(door, 4, true) and door.state == "Opened" and not blocked)
	assert(aperture.open(door, 5, true))
	assert(not aperture.fullyClosed(door, cancelled))
	local latest: any = assert(aperture.close(door, 6, true))
	assert(not aperture.open(door, 5, true) and not aperture.open(door, 7, false))
	assert(not aperture.fullyClosed(door, cancelled))
	assert(not aperture.fullyClosed(door, table.clone(latest)))
	assert(not blocked and edits == 2 and site.revision == 2)
	assert(aperture.fullyClosed(door, latest) and not aperture.fullyClosed(door, latest))
	assert(blocked and edits == 3)
	assert(aperture.open(door, 8, true) and not blocked and edits == 4)

	return true, nil
end
