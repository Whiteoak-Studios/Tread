--[[
    What the run's files share: the places a Heartbeat takes in its tick as
    the readout names them, a lever's state as a line prints it, and the
    first real player's character
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

-- Each place a Heartbeat takes in its tick as the readout names it, from the one that ran the tick, the last any later
local PLACES: { string } = { "the tick's Heartbeat", "the one after", "the one after that", "later" }

local Common = {
	PLACES = PLACES,
}

-- A lever's state as the start line prints it
function Common.onOff(on: any): string
	return on and "on" or "off"
end

-- The first real player's character on the server, nil while no real player has one
function Common.followed(server: Tread.Server): Tread.Character?
	for _, target: Tread.Target in server:getAll() do
		-- An NPC has no player, and a bot's is no Instance
		local owner: any = (target :: any).player
		if typeof(owner) == "Instance" then
			return target :: Tread.Character
		end
	end

	return nil
end

return Common
