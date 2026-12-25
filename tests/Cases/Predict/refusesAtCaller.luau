--[[
    Prediction's refusal of a call before Predict.start names the line that
    called the member, for each member that needs the start
--]]

--!strict
local Environment = require("../../Environment")

local PREDICT: string = "src/Client/Predict.luau"
local SAYS: string = "Predict.start must run before any other Predict call"

return function (): (boolean, string | nil)
	local Predict: any = Environment.load(PREDICT)

	-- Each member's call, its one statement on the line after its function opens
	local calls: { [string]: () -> () } = {
		frame = function ()
			Predict.frame(0)
		end,
		receive = function ()
			Predict.receive(buffer.create(0))
		end,
		eye = function ()
			Predict.eye()
		end,
		state = function ()
			Predict.state()
		end,
		drawn = function ()
			Predict.drawn()
		end,
		hold = function ()
			Predict.hold(nil)
		end,
		reset = function ()
			Predict.reset()
		end,
	}

	for member: string, call: () -> () in calls do
		local passed: boolean, message: any = pcall(call)
		local at: string = `{debug.info(call, "s")}:{debug.info(call, "l") + 1}: {SAYS}`

		if passed then
			return false, `Predict.{member} ran before Predict.start`
		elseif string.find(tostring(message), at, 1, true) ~= 1 then
			return false, `Predict.{member}'s refusal read "{message}", where it names the line that called it, {at}`
		end
	end

	return true, nil
end
