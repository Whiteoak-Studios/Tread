--[[
    A moderator switching before receiving the first block can lose the
    block for the switch itself. Its replacement after tick wrap must set
    the clock on the same side of the wrap as the restart floor.
--]]

--!strict
local Viewer = require("../../Fixtures/Interpolate/Viewer")

return function (): (boolean, string?)
	local viewer = Viewer.new()
	local interpolate: any = viewer.Interpolate
	interpolate.restart(65535)
	viewer.send({ tick = 0, sequence = 2 })
	viewer.send({ tick = 1, sequence = 3 })
	local newest: number, mask: number = interpolate.received()
	if newest ~= 3 or mask ~= 1 then
		return false, `A restart at tick 65535 dropped the next view's block, acknowledgment {newest} mask {mask}`
	end

	return true, nil
end
