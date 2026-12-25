--[[
    The history's refusal of an epoch a sample's bits don't hold names the
    line that called the member, for lying, write and seed alike
--]]

--!strict
local Environment = require("../../Environment")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local AT: vector = vector.create(0, 2, 0)
local SLOT: number = 5
local TICK: number = 1
local WIDE_EPOCH: number = 300 -- One a u8 doesn't hold
local SAYS: string = "A sample's epoch is a u8"

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local tread: any = globals.game:GetService("ReplicatedStorage").Packages.Tread
	local Example: any = globals.require(globals.game:GetService("ServerScriptService").Fixtures.Config.Example)
	local History: any = globals.require(tread.Server.History)
	local Slots: any = globals.require(tread.Server.Slots)
	local State: any = globals.require(tread.Step.State)

	Slots.start(Example.server().slots.reserve)
	History.start(Example.shared(), Example.server())

	local state: any = State.new()
	state.epoch = WIDE_EPOCH

	-- Each member's call, its one statement on the line after its function opens
	local calls: { [string]: () -> () } = {
		lying = function ()
			History.lying(SLOT, AT, 0, WIDE_EPOCH)
		end,
		write = function ()
			History.write(SLOT, TICK, state, 0, nil)
		end,
		seed = function ()
			History.seed(SLOT, TICK, { epoch = WIDE_EPOCH, platform = 0, position = AT, yaw = 0 })
		end,
	}

	for member: string, call: () -> () in calls do
		local passed: boolean, message: any = pcall(call)
		local at: string = `{debug.info(call, "s")}:{debug.info(call, "l") + 1}: {SAYS}`

		if passed then
			return false, `History.{member} took the epoch {WIDE_EPOCH}`
		elseif string.find(tostring(message), at, 1, true) ~= 1 then
			return false, `History.{member}'s refusal read "{message}", where it names the line that called it, {at}`
		end
	end

	return true, nil
end
