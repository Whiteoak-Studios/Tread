--[[
    Where each doorway and window marker's pair stands in the openings
    check: the opening's axis and each body's feet
--]]

--!strict
--!native
local ServerScriptService = game:GetService("ServerScriptService")

local RevealShapes = require(ServerScriptService.Server.Config.Types.RevealShapes)

local LEVEL: number = 1e-6 -- Below this a marker's axis flattened onto the ground has no direction

type Free = RevealShapes.Free
type Placement = RevealShapes.Placement
type Sizes = RevealShapes.Sizes

local Markers = {}

-- A marker's axis flattened onto the ground, as a unit vector
local function level(axis: Vector3): Vector3
	local flat: Vector3 = Vector3.new(axis.X, 0, axis.Z)
	if flat.Magnitude < LEVEL then
		error("A marker turned off level gives no horizontal axis to find its opening's along")
	end

	return flat.Unit
end

--[[
    Where an opening's pair stands. Its axis is the marker's horizontal
    axis whose shorter side, cast probe studs both ways, is the longer, and
    the viewer's side the roomier along it. The target's hull is centered at
    the marker's height just inside, and the viewer's eye at it, out to view
--]]

function Markers.place(marker: CFrame, free: Free, sizes: Sizes): Placement
	local center: Vector3 = marker.Position
	local axis: Vector3 = Vector3.zero
	local widest: number = -math.huge

	for _, candidate: Vector3 in { level(marker.RightVector), level(marker.LookVector) } do
		local shorter: number = math.min(free(center, candidate * sizes.probe), free(center, -candidate * sizes.probe))
		if shorter > widest then
			axis = candidate
			widest = shorter
		end
	end

	local reach: number = sizes.view + sizes.radius + sizes.margin
	local normal: Vector3 = axis
	local room: number = free(center, axis * reach)
	local back: number = free(center, -axis * reach)
	if back > room then
		normal = -axis
		room = back
	end

	local out: number = math.min(sizes.view, room - sizes.radius - sizes.margin)

	return {
		normal = normal,
		target = center - normal * (sizes.radius + sizes.inside) - Vector3.new(0, sizes.standing / 2, 0),
		viewer = center + normal * out - Vector3.new(0, sizes.eye, 0),
	}
end

return Markers
