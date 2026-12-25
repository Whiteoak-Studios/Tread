--[[
    Waits for a promise and gives whether it held, its failure added to the
    problems given as a line of its own
--]]

--!strict
return function (promise: any, problems: { string }): boolean
	local ok: boolean, failure: any = promise:await()
	if not ok then
		table.insert(problems, tostring(failure))
	end

	return ok
end
