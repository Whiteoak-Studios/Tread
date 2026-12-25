--[[
    The fixture ballistics both realms run: where a bullet's segment first
    meets a capsule, and the nearest zone it strikes on one target, its body
    capsule the broad check, for the server's fixture and the shooter's view
--]]

--!strict
--!native
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

-- What a hotbar slot fires, as the ballistics config lists them
export type Weapon = {
	speed: number, -- Studs a second
	range: number, -- Studs it flies before it falls short
}

local Ballistics = {}

--[[
    The ray parameter at which a line enters a sphere, from its start's
    offset to the center: 0 when it starts inside, nil when it never does.
    The offset stays in numbers, and its cross product with the direction
    gives the gap to the center, since a Vector3's 32-bit products would
    round away the small difference between two long squared ranges
--]]

local function sphere(
	x: number,
	y: number,
	z: number,
	unit: Vector3,
	speedSquared: number,
	radiusSquared: number
): number?
	local outside: number = x * x + y * y + z * z - radiusSquared
	if outside <= 0 then
		return 0
	end

	local along: number = x * unit.X + y * unit.Y + z * unit.Z
	if along >= 0 then
		return nil
	end

	local a: number = y * unit.Z - z * unit.Y
	local b: number = z * unit.X - x * unit.Z
	local c: number = x * unit.Y - y * unit.X
	local square: number = radiusSquared * speedSquared - (a * a + b * b + c * c)
	if square < 0 then
		return nil
	end

	-- The smaller root, written so a start just outside the sphere loses no digits
	return outside / (-along + math.sqrt(square))
end

-- The nearer of two parameters, either of which may be missing
local function nearer(first: number?, second: number?): number?
	if first == nil then
		return second
	elseif second == nil then
		return first
	end

	return math.min(first, second)
end

--[[
    The ray parameter at which a line enters a capsule's side between its
    two end points, from its start's offset to the first: 0 when it starts
    inside, nil when it never does. The offset and the direction are both
    crossed with the axis, which leaves the plane square to it, so a line
    along the axis, or an axis with no length, meets only the ends' spheres
--]]

local function cylinder(
	x: number,
	y: number,
	z: number,
	unit: Vector3,
	shape: Tread.Shape,
	radiusSquared: number
): number?
	local a: number = shape.to.X - shape.from.X
	local b: number = shape.to.Y - shape.from.Y
	local c: number = shape.to.Z - shape.from.Z
	local axisSquared: number = a * a + b * b + c * c
	local height: number = x * a + y * b + z * c

	-- The offset crossed with the axis
	local u: number = y * c - z * b
	local v: number = z * a - x * c
	local w: number = x * b - y * a
	local outside: number = u * u + v * v + w * w - radiusSquared * axisSquared
	if outside <= 0 then
		-- Past either end, that end's sphere is what a line meets first
		if height >= 0 and height <= axisSquared and axisSquared > 0 then
			return 0
		end

		return nil
	end

	-- The direction crossed with the axis
	local i: number = unit.Y * c - unit.Z * b
	local j: number = unit.Z * a - unit.X * c
	local k: number = unit.X * b - unit.Y * a
	local along: number = u * i + v * j + w * k
	if along >= 0 then
		return nil
	end

	-- The scalar triple product measures the gap between the two lines
	local gap: number = x * i + y * j + z * k
	local square: number = radiusSquared * (i * i + j * j + k * k) - gap * gap
	if square < 0 then
		return nil
	end

	local at: number = outside / (-along + math.sqrt(axisSquared * square))
	local level: number = height + at * (unit.X * a + unit.Y * b + unit.Z * c)
	if level < 0 or level > axisSquared then
		return nil
	end

	return at
end

--[[
    Studs along a segment, from its start, at which it first meets a
    capsule: 0 when it starts inside, else the nearest of its entries
    through the side between the two end points and through either end's
    sphere, or nil when it never meets it within its length. A direction
    kept in a Vector3 is only close to a unit long, so the entry is turned
    into studs before the length ends it
--]]

function Ballistics.enter(from: Vector3, unit: Vector3, length: number, shape: Tread.Shape): number?
	local x: number = from.X - shape.from.X
	local y: number = from.Y - shape.from.Y
	local z: number = from.Z - shape.from.Z
	local radiusSquared: number = shape.radius * shape.radius
	local speedSquared: number = unit.X * unit.X + unit.Y * unit.Y + unit.Z * unit.Z

	local low: number? = sphere(x, y, z, unit, speedSquared, radiusSquared)
	local high: number? =
		sphere(from.X - shape.to.X, from.Y - shape.to.Y, from.Z - shape.to.Z, unit, speedSquared, radiusSquared)
	local side: number? = cylinder(x, y, z, unit, shape, radiusSquared)

	local at: number? = nearer(side, nearer(low, high))
	if at == nil then
		return nil
	end

	local distance: number = at * math.sqrt(speedSquared)
	if distance <= length then
		return distance
	end

	return nil
end

--[[
    The nearest zone of one target a segment meets and how far along it,
    or nil and 0 when it misses: its body capsule is the broad check, and
    only its zones can be struck

    @ unit | the segment's direction, a unit vector, which it runs length studs along
--]]

function Ballistics.zone(
	from: Vector3,
	unit: Vector3,
	length: number,
	body: Tread.Shape,
	zones: { [string]: Tread.Shape }
): (string?, number)
	if not Ballistics.enter(from, unit, length, body) then
		return nil, 0
	end

	local nearest: string? = nil
	local nearestDistance: number = 0

	for name: string, shape: Tread.Shape in zones do
		local distance: number? = Ballistics.enter(from, unit, length, shape)
		if distance and (nearest == nil or distance < nearestDistance) then
			nearest = name
			nearestDistance = distance
		end
	end

	return nearest, nearestDistance
end

return Ballistics
