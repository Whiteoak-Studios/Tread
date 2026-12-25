--[[
    The engine check's settings: the value its crossing copies each way, and
    how many crossings it times
--]]

--!strict
return {
	crossings = 100000, -- Crossings timed each way

	-- A value at the play bound's edge, one float32 rounds and a quantized height, each kept whole by a copy
	sample = Vector3.new(8191.998046875, 0.1, -1100.01953125),
}
