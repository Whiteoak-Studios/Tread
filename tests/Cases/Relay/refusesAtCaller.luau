--[[
    The relay's refusal of a value that is no slot names the line that
    called the member, for each member that takes a slot
--]]

--!strict
local Environment = require("../../Environment")

local HARNESS: string = "tests/Fixtures/Relay/Harness.luau"
local NOT_SLOT: number = 4096 -- One past the slot table's last slot

return function (): (boolean, string | nil)
	local Harness: any = Environment.load(HARNESS)
	Harness.new()
	local Relay: any = Harness.Relay

	-- Each member's call, its one statement on the line after its function opens
	local calls: { [string]: () -> () } = {
		isSent = function ()
			Relay.isSent(nil, NOT_SLOT)
		end,
		viewersOf = function ()
			Relay.viewersOf(NOT_SLOT)
		end,
		wearing = function ()
			Relay.wearing(NOT_SLOT)
		end,
		setLook = function ()
			Relay.setLook(NOT_SLOT, {})
		end,
		setInvisible = function ()
			Relay.setInvisible(NOT_SLOT, true)
		end,
		shotNear = function ()
			Relay.shotNear({}, NOT_SLOT)
		end,
		reveal = function ()
			Relay.reveal(NOT_SLOT)
		end,
	}

	for member: string, call: () -> () in calls do
		local passed: boolean, message: any = pcall(call)
		local at: string = `{debug.info(call, "s")}:{debug.info(call, "l") + 1}: Relay.{member} `

		if passed then
			return false, `Relay.{member} took {NOT_SLOT} as a slot`
		elseif string.find(tostring(message), at, 1, true) ~= 1 then
			return false, `Relay.{member}'s refusal read "{message}", where it names the line that called it, {at}`
		end
	end

	return true, nil
end
