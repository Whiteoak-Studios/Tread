--[[
    Waits a frame at a time until done says so or the seconds given pass,
    and gives whether it got there
--]]

--!strict
local RunService = game:GetService("RunService")

return function (seconds: number, done: () -> boolean): boolean
	local deadline: number = os.clock() + seconds

	while not done() do
		if os.clock() >= deadline then
			return false
		end

		RunService.Heartbeat:Wait()
	end

	return true
end
