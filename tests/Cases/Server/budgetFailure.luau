--[[
    Volt's budget failure on Tread's scope, a drop of OwnerStates past the
    generated module's budget, is reported as budget with the bot it
    dropped them for and Volt's own detail
--]]

--!strict
local Rig = require("../../Fixtures/Server/Rig")

local ALLOWANCE: number = 1 -- Bytes a second Volt gives way at, less than one OwnerState
local TICKS: number = 4 -- Ticks of OwnerStates sent to the bot over that budget
local DETAIL: string = "over the budget" -- How Volt's detail for a budget drop begins

return function (): (boolean, string | nil)
	local rig: Rig.Rig = Rig.new()
	local server: any = rig:start()
	local network: any = rig:require(rig.tread.Network.Server)

	local bot: any = rig.mock:addBot("Bot")
	server:create(bot, rig:at(0, 0))
	network.budget(ALLOWANCE)
	rig:tick(TICKS)

	local reported: { Rig.Heard } = rig:reportedFor("budget", bot)
	local first: Rig.Heard? = reported[1]
	if not first then
		return false, `{TICKS} ticks of OwnerStates over a budget of {ALLOWANCE} B/s gave the bot no budget report`
	end

	local measurement: number | string = first.measurement
	if type(measurement) ~= "string" or string.sub(measurement, 1, #DETAIL) ~= DETAIL then
		return false, `The budget report's measurement was {measurement}, not Volt's detail`
	end

	return true, nil
end
