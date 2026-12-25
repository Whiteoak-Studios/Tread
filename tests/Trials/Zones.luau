--[[
    Two trial allowances on authored DevRig hit shapes, kept apart from
    the game's table and from the boxes the controller moves
--]]

--!strict
type Shape = { from: any, to: any, radius: number }
type Posture = { body: Shape, zones: { [string]: Shape }, waist: number }
type Hits = { Stand: Posture, Crouch: Posture, Downed: Posture, bend: number }
type Segment = { number }
type Axis = { [string]: Segment }

local NARROW: number = 0.075 -- Half of the proposed increase in diameter, in studs
local WIDE: number = 0.15 -- The same increase applied to the radius instead
local ASIDE: { [string]: number } = { left = -1, right = 1 }

-- Start and end of the axis in studs above the feet, then radius. Torso radii come from the dev table.
-- Stand uses the R15 template at rest. Crouch brings its knees forward. Downed runs along Z, head first.
local STAND: Axis = {
	body = { 0, 1.2, 0, 0, 3.4, 0, 2.45 },
	head = { 0, 4.58, 0, 0, 4.59, 0, 0.6 },
	chest = { 0, 2.4, 0, 0, 3.2, 0 },
	lowerTorso = { 0, 2.2, 0, 0, 2.4, 0 },
	UpperArm = { 1.5, 3.28, 0, 1.5, 3.45, 0, 0.5 },
	LowerArm = { 1.5, 2.75, 0, 1.5, 2.8, 0, 0.5 },
	Hand = { 1.15, 2.15, 0, 1.85, 2.15, 0, 0.15 },
	UpperLeg = { 0.5, 1.47, 0, 0.5, 1.69, 0, 0.5 },
	LowerLeg = { 0.5, 0.7, 0, 0.5, 0.9, 0, 0.5 },
	Foot = { 0.5, 0.15, -0.35, 0.5, 0.15, 0.35, 0.15 },
}

local CROUCH: Axis = {
	body = { 0, 1, 0, 0, 2.1, 0, 2.45 },
	head = { 0, 2.74, -0.3, 0, 2.75, -0.3, 0.6 },
	chest = { 0, 1.5, 0, 0, 1.88, -0.15 },
	lowerTorso = { 0, 1.3, 0, 0, 1.5, 0 },
	UpperArm = { 1.5, 1.96, -0.04, 1.5, 2.13, -0.15, 0.5 },
	LowerArm = { 1.5, 1.57, -0.52, 1.5, 1.62, -0.48, 0.5 },
	Hand = { 1.15, 1.32, -1, 1.85, 1.32, -1, 0.15 },
	UpperLeg = { 0.5, 1.08, -0.55, 0.5, 1.19, -0.36, 0.5 },
	LowerLeg = { 0.5, 0.61, -0.39, 0.5, 0.76, -0.52, 0.5 },
	Foot = { 0.5, 0.15, -0.35, 0.5, 0.15, 0.35, 0.15 },
}

local DOWNED: Axis = {
	body = { 0, 0.6, 2.1, 0, 0.6, -2.3, 2.2 },
	head = { 0, 0.6, -2.08, 0, 0.6, -2.09, 0.6 },
	chest = { 0, 0.6, 0.1, 0, 0.6, -1 },
	lowerTorso = { 0, 0.6, 0.3, 0, 0.6, 0.1 },
	UpperArm = { 1.5, 0.6, -0.78, 1.5, 0.6, -0.95, 0.5 },
	LowerArm = { 1.5, 0.6, -0.25, 1.5, 0.6, -0.3, 0.5 },
	Hand = { 1.15, 0.6, 0.35, 1.85, 0.6, 0.35, 0.15 },
	UpperLeg = { 0.5, 0.6, 1.03, 0.5, 0.6, 0.81, 0.5 },
	LowerLeg = { 0.5, 0.6, 1.8, 0.5, 0.6, 1.6, 0.5 },
	Foot = { 0.5, 0.6, 2, 0.5, 0.6, 2.7, 0.15 },
}

local Zones = { narrow = NARROW, wide = WIDE }

-- Only paired limbs mirror across X. The body and both torso halves take neither allowance.
local function posture(points: any, control: Posture, source: Axis, allowance: number): Posture
	local function capsule(line: Segment, side: number, radius: number): Shape
		return {
			from = points.new(line[1] * side, line[2], line[3]),
			to = points.new(line[4] * side, line[5], line[6]),
			radius = radius,
		}
	end

	local zones: { [string]: Shape } = {}
	for name: string, line: Segment in source do
		if name == "body" then
			continue
		elseif name == "chest" or name == "lowerTorso" then
			zones[name] = capsule(line, 1, control.zones.chest.radius)
		elseif name == "head" then
			zones[name] = capsule(line, 1, line[7] + allowance)
		else
			for prefix: string, side: number in ASIDE do
				zones[`{prefix}{name}`] = capsule(line, side, line[7] + allowance)
			end
		end
	end

	return { waist = control.waist, body = capsule(source.body, 1, source.body[7]), zones = zones }
end

--[[
    The same two sets of zones for the Studio template and the Lune cases

    @ points | Vector3 in either runtime
--]]

function Zones.new(points: any, control: Hits, allowance: number): Hits
	assert(allowance == NARROW or allowance == WIDE, "Unknown allowance")

	return {
		Stand = posture(points, control.Stand, STAND, allowance),
		Crouch = posture(points, control.Crouch, CROUCH, allowance),
		Downed = posture(points, control.Downed, DOWNED, allowance),
		bend = control.bend,
	}
end

--[[
    The damage group of a named zone. The split at the waist changes
    placement only. It cannot give two torso hits for the same shot.
--]]

function Zones.group(name: string): string
	return (name == "chest" or name == "lowerTorso") and "torso" or name
end

--[[
    First entry, then byte order of the zone name on exact ties. The broad
    check is optional so the same test can try every zone directly.
--]]

function Zones.first(
	enter: (any, any, number, Shape) -> number?,
	placed: Posture,
	start: any,
	unit: any,
	length: number,
	broad: boolean
): (string?, number)
	if broad and enter(start, unit, length, placed.body) == nil then
		return nil, 0
	end

	local first: string? = nil
	local distance: number = 0
	for name: string, shape: Shape in placed.zones do
		local entry: number? = enter(start, unit, length, shape)
		if entry and (not first or entry < distance or (entry == distance and name < first)) then
			first = name
			distance = entry
		end
	end

	return first, distance
end

return Zones
