--[[
    A triangular ridge on the server rig's floor. On either side of the
    crest the surface is linear, so only the ends, crest and gap edge
    can minimize clearance on a segment
--]]

--!strict
local CREST: number = 1008 -- Eight studs above the floor at X zero
local SLOPE: number = 2
local EDGE: number = 4 -- Open gap on the positive Z side

local Ridge = {}

local function inside(origin: Vector3, direction: Vector3, t: number): boolean
	if t < 0 or t > 1 then
		return false
	end

	local height: number = CREST - SLOPE * math.abs(origin.X + t * direction.X)

	return origin.Z + t * direction.Z <= EDGE and origin.Y + t * direction.Y <= height
end

-- The entire segment matters, including an occupied start and a tangent at just one point
function Ridge.blocked(origin: Vector3, direction: Vector3): boolean
	return inside(origin, direction, 0)
		or inside(origin, direction, 1)
		or (direction.X ~= 0 and inside(origin, direction, -origin.X / direction.X))
		or (direction.Z ~= 0 and inside(origin, direction, (EDGE - origin.Z) / direction.Z))
end

return Ridge
