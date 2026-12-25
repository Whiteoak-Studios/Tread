--[[
    The dev server's harness mounts a folder holding an init.luau as Rojo
    does, one ModuleScript with the folder's other files its children:
    dev/Server/Limiter, with Histogram beside its init
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local limiter: any = loaded.game:GetService("ServerScriptService").Server:FindFirstChild("Limiter")
	local histogram: any = limiter and limiter:FindFirstChild("Histogram")

	if not limiter or limiter.ClassName ~= "ModuleScript" then
		return false, `dev/Server/Limiter was mounted as {limiter and limiter.ClassName}, not one ModuleScript`
	elseif not histogram or histogram.ClassName ~= "ModuleScript" then
		return false, "dev/Server/Limiter's Histogram is not a ModuleScript child of the Limiter module"
	elseif limiter:FindFirstChild("init") then
		return false, "dev/Server/Limiter's init.luau was mounted as a child of its own module"
	end

	return true, nil
end
