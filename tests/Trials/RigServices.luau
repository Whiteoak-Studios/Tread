--[[
    Lune shares its class registrations across every case in one run.
    Other rig cases may already have installed either stand-in.
--]]

--!strict
local roblox: any = require("@lune/roblox")

local ready: boolean = false

local function register(implement: any, kind: string, class: string, name: string, callback: any)
	local success, problem = pcall(implement, class, name, callback)
	if not success then
		local duplicate: string = "class '" .. class .. "' already registered " .. kind .. " '" .. name .. "'"
		if not string.find(tostring(problem), duplicate, 1, true) then
			error(problem)
		end
	end
end

return function ()
	if ready then
		return
	end

	register(roblox.implementProperty, "property", "RunService", "PreSimulation", function (_: any): any
		return {
			Connect = function (_: any, _: () -> ()): any
				return { Disconnect = function (_: any) end }
			end,
		}
	end)
	register(
		roblox.implementMethod,
		"method",
		"Workspace",
		"BulkMoveTo",
		function (_: any, parts: { any }, cframes: { any }, _: any)
			for index: number, part: any in parts do
				part.CFrame = cframes[index]
			end
		end
	)

	ready = true
end
