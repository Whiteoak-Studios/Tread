--[[
    Whether a call errors with a message holding the text given, opening on
    the position that raised it, so a case tells the refusal it means from
    any other failure and from one raised at no position or too high
--]]

--!strict
local POSITION: string = "^(.-:%d+: )" -- The position an error at level 1 or above opens its message with

--[[
    Calls the call from a line of its own, the one a member's refusal at
    level 2 names when the call is the member itself
--]]

local function attempt(call: (...any) -> ...any, ...: any): ...any
	return call(...)
end

local SOURCE: string = `{debug.info(attempt, "s")}:` -- Where a position in this fixture starts
local CALLED: string = `{SOURCE}{debug.info(attempt, "l") + 1}: ` -- The line in attempt that calls

return function (text: string, call: (...any) -> ...any, ...: any): (boolean, string)
	local ran: boolean, message: any = pcall(attempt, call, ...)
	local shown: string = `{message}`
	local at: string? = string.match(shown, POSITION)

	if ran then
		return false, "it ran without an error"
	elseif not string.find(shown, text, 1, true) then
		return false, `it errored with {message}, which doesn't hold {text}`
	elseif not at then
		return false, `it errored with {message}, which names no position`
	elseif string.find(at, SOURCE, 1, true) == 1 and at ~= CALLED then
		return false, `it errored with {message}, which names a line above the one that called it`
	end

	return true, shown
end
