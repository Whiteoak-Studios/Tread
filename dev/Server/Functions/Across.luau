--[[
    How far apart two points are across the ground, their heights left out,
    as the dev scenarios measure a body's travel
--]]

--!strict
return function (from: Vector3, to: Vector3): number
	return Vector3.new(to.X - from.X, 0, to.Z - from.Z).Magnitude
end
