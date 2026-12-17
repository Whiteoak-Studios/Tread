--[[
    The folder module's sibling: what the dev scope's client module answers
    where it runs, and the Random its scope holds, so a case sees which
    require ran it and with which globals
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

return {
	network = require(ReplicatedStorage.Shared.Network.Client),
	random = Random,
}
