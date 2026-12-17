--[[
    The interpolation's refusals of a pose or a sample before its start and
    of a callback that is no function name the line that called the member
--]]

--!strict
local Environment = require("../../Environment")

local INTERPOLATE: string = "src/Client/Interpolate.luau"
local SIGNALS: { string } = { "onReveal", "onHide", "onDress", "onHold", "onFootstep" }

return function (): (boolean, string | nil)
	local Interpolate: any = Environment.load(INTERPOLATE)
	local empty: buffer = buffer.create(0) -- The window's ticks and records, never read before the start

	-- Each member's call, its one statement on the line after its function opens
	local calls: { [string]: () -> () } = {
		pose = function ()
			Interpolate.pose(0, {})
		end,
		sample = function ()
			Interpolate.sample(empty, empty, 0, 0, 1, 0, {})
		end,
	}

	for _, member: string in SIGNALS do
		calls[member] = function ()
			Interpolate[member]("callback")
		end
	end

	for member: string, call: () -> () in calls do
		local passed: boolean, message: any = pcall(call)
		local at: string = `{debug.info(call, "s")}:{debug.info(call, "l") + 1}: Interpolate.{member} `

		if passed then
			return false, `Interpolate.{member} took a call it should refuse`
		elseif string.find(tostring(message), at, 1, true) ~= 1 then
			return false,
				`Interpolate.{member}'s refusal read "{message}", where it names the line that called it, {at}`
		end
	end

	return true, nil
end
