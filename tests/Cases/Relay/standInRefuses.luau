--[[
    The relay's stand-in pool refuses settings carrying what an Actor's
    boundary refuses, a function, an Instance or a table with a metatable,
    as the pool's own would
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local StandIn = require("../../Fixtures/Relay/StandIn")

local WORKERS: number = 1 -- A pool of one, since the stand-in refuses the settings before it makes any worker

return function (): (boolean, string | nil)
	local refused: { [string]: any } = {
		["a function"] = function () end,
		["an Instance"] = roblox.Instance.new("Folder"),
		["a metatable"] = setmetatable({}, {}),
	}

	for what: string, value: any in refused do
		local took: boolean, why: any = pcall(StandIn.new, WORKERS, "RelayWorkers", nil, { nested = { value } })
		if took or not string.find(`{why}`, "can't cross", 1, true) then
			return false, `The stand-in took settings carrying {what}: {why}`
		end
	end

	return true, nil
end
