--[[
    A replacement after a full generation wrap may have the same generation
    and action numbers. Only the current token can close it.
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local aperture: any = loaded.require(loaded.game:GetService("ServerScriptService").Server.Aperture)
	local count: number =
		loaded.require(loaded.game:GetService("ReplicatedStorage").Packages.Tread.Constants).GENERATIONS
	local edits: number = 0
	local server: any = {
		overlaps = function (): boolean
			return false
		end,
		occlusionChanged = function ()
			edits += 1
		end,
	}
	local site: any = aperture.new(server, {}, function () end)
	local old: any = assert(aperture.place(site))
	assert(aperture.open(old, 1, true))
	local stale: any = assert(aperture.close(old, 2, true))
	assert(aperture.remove(old) and not aperture.remove(old))
	assert(edits == 3, "Removing the open door did not retire its footprint exactly once")

	for _ = 1, count - 1 do
		local replacement: any = assert(aperture.place(site))
		assert(replacement.generation ~= old.generation and aperture.remove(replacement))
	end

	local door: any = assert(aperture.place(site))
	assert(aperture.open(door, 1, true))
	local token: any = assert(aperture.close(door, 2, true))
	assert(token.generation == stale.generation and token.sequence == stale.sequence)
	assert(not aperture.fullyClosed(old, stale) and not aperture.fullyClosed(door, stale))
	assert(not aperture.open(old, 3, true) and door.state == "Opened")
	assert(aperture.fullyClosed(door, token) and door.state == "Closed")
	assert(edits == 3 + 2 * (count - 1) + 3 and site.revision == edits)

	return true, nil
end
