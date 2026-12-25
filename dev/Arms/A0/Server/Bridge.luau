--[[
    Reads the value a session sets on the arm's server script to start a
    run in Studio: a scenario and a whole-number seed, such as "S4 1"
--]]

--!strict
local REQUEST: string = "^(%S+)%s+(%S+)$" -- A scenario's name, then its seed, with nothing around them

local Bridge = {}

--[[
    The scenario and seed a value asks for, or nil for both when it is not a
    name and a whole number apart
--]]

function Bridge.parse(value: string): (string?, number?)
	local scenario: string?, text: string? = string.match(value, REQUEST)
	local seed: number? = text and tonumber(text)

	-- A seed's remainder by 1 is 0 only for a whole, finite number
	if not scenario or not seed or seed % 1 ~= 0 then
		return nil, nil
	end

	return scenario, seed
end

return Bridge
