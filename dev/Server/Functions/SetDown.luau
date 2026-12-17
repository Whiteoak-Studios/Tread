--[[
    Sets every real player holding a character down beside the first bot a
    load built, each a further step along X, as the load's opening
--]]

--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local BESIDE: number = require(ServerScriptService.Server.Config.ClientCost).beside
local LIFT: number = require(ServerScriptService.Server.Config.ClientCost).lift

-- The fleet's entry as the opening reads it, written out so this file loads without the fleet's own module
type Entry = { character: Tread.Character }

--[[
    The opening for the load named, which finds each player's character
    through characterOf, the caller's game's own lookup

    @ characterOf | Game.characterOf, handed in so this file loads without the dev game's module
--]]

return function (load: string, characterOf: (player: Player) -> Tread.Character?): (entries: { any }) -> ()
	return function (entries: { any })
		local first: Entry? = entries[1]
		if not first then
			error(`{load} built no bot to set the real players down beside`, 0)
		end

		local feet: Vector3 = first.character:getState().root
		for index: number, player: Player in Players:GetPlayers() do
			local character: Tread.Character? = characterOf(player)
			if character then
				character:teleport(CFrame.new(feet + Vector3.new(BESIDE * index, LIFT, 0)))
			end
		end
	end
end
