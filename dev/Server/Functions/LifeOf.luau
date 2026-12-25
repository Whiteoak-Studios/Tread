--[[
    A character's slot and generation, which its handle keeps private, for
    a dev check that names the character by them
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

return function (character: Tread.Character): (number, number)
	local inner: any = character
	return inner._slot, inner._generation
end
