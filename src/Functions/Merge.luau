--[[
    Merges each part's functions onto a module's table, stopping the load
    at a name two of its files define
--]]

--!strict
return function (into: any, parts: { any }, module: string)
	for _, part in parts do
		for name: string, member in part do
			assert(into[name] == nil, `{module}.{name} is defined twice`)
			into[name] = member
		end
	end
end
