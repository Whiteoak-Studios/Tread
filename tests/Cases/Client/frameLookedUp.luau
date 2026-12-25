--[[
    Each rendered frame calls _frame through the client's class table, so a
    wrap put on it after the start, as the G5 instrument puts one, runs for
    every frame from the next on, and putting the original back ends it
--]]

--!strict
local Handle = require("../../Fixtures/Client/Handle")

local FRAMES: number = 3

return function (): (boolean, string | nil)
	local rig: any = Handle.new()
	local Client: any = rig.Client
	local frame: any = Client._frame

	local wrapped: number = 0
	Client._frame = function (self: any, dt: number)
		wrapped += 1
		frame(self, dt)
	end

	rig.handshake()
	rig.frames(FRAMES)

	if wrapped ~= FRAMES then
		return false, `A wrap on Client._frame after the start ran for {wrapped} of {FRAMES} frames`
	end

	Client._frame = frame
	rig.frames(FRAMES)

	if wrapped ~= FRAMES then
		return false, `The wrap still ran after the original was put back, {wrapped - FRAMES} times`
	end

	return true, nil
end
