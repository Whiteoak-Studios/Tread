--[[
    LifeOf gives a character handle's private slot and generation, in that
    order and nothing more, read off a stand-in handle holding known ones
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")

local SLOT: number = 7
local GENERATION: number = 3

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local server: any = loaded.game:GetService("ServerScriptService").Server
	local LifeOf: any = loaded.require(server.Functions.LifeOf)

	local handle: { [string]: any } = { _slot = SLOT, _generation = GENERATION }
	local count: number = select("#", LifeOf(handle))
	local slot: number, generation: number = LifeOf(handle)

	if count ~= 2 or slot ~= SLOT or generation ~= GENERATION then
		return false, `LifeOf gave {count} values, {slot} and {generation}, not {SLOT} and {GENERATION}`
	end

	return true, nil
end
