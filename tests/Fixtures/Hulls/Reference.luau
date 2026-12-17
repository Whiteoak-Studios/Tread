--[[
    The hull tests as a walk of every body runs them with no grid, the
    reference the grid case holds Hulls.sweep, Hulls.block and Hulls.overlaps
    against
--]]

--!strict
local Reference = {}

-- Whether a body's hull blocks others, as the module reads it
local function blocks(other: any, state: any): boolean
	return other ~= state and other.moveMode == "Walk" and other.posture ~= "Downed"
end

--[[
    Hulls.sweep's walk of every body as it runs with no grid, the nearest
    entry kept and the first of a tie, with how many bodies meet the box at
    that distance
--]]

function Reference.sweep(
	Hulls: any,
	margin: number,
	state: any,
	center: vector,
	size: vector,
	direction: vector,
	world: any
): (number, vector, any, number)
	local nearest: number = math.huge
	local normal: vector = vector.zero
	local body: any = nil
	local ties: number = 0

	local length: number = math.sqrt(direction.x * direction.x + direction.y * direction.y + direction.z * direction.z)
	if state.moveMode ~= "Walk" or length == 0 then
		return nearest, normal, body, ties
	end

	local settings: any = world.settings
	local radius: number = settings.radius
	local halfX: number = size.x / 2 + radius
	local halfZ: number = size.z / 2 + radius

	local endX: number = center.x + direction.x
	local endZ: number = center.z + direction.z
	local lowX: number = math.min(center.x, endX) - halfX - margin
	local highX: number = math.max(center.x, endX) + halfX + margin
	local lowZ: number = math.min(center.z, endZ) - halfZ - margin
	local highZ: number = math.max(center.z, endZ) + halfZ + margin

	for _, other: any in world.bodies do
		local at: vector = other.position
		if at.x < lowX or at.x > highX or at.z < lowZ or at.z > highZ then
			continue
		end

		if blocks(other, state) then
			local otherHalf: number = Hulls.height(other, settings) / 2

			local enterX: number, exitX: number = Hulls.slab(at.x - center.x, halfX, direction.x)
			local enterY: number, exitY: number =
				Hulls.slab(at.y + otherHalf - center.y, size.y / 2 + otherHalf, direction.y)
			local enterZ: number, exitZ: number = Hulls.slab(at.z - center.z, halfZ, direction.z)
			local enter: number = math.max(enterX, enterY, enterZ)
			local exit: number = math.min(exitX, exitY, exitZ)

			if enter >= 0 and enter < exit and enter <= 1 then
				if enter * length < nearest then
					nearest = enter * length
					body = other
					ties = 1

					if enter == enterX then
						normal = vector.create(-math.sign(direction.x), 0, 0)
					elseif enter == enterY then
						normal = vector.create(0, -math.sign(direction.y), 0)
					else
						normal = vector.create(0, 0, -math.sign(direction.z))
					end
				elseif enter * length == nearest then
					ties += 1
				end
			end
		end
	end

	return nearest, normal, body, ties
end

--[[
    Hulls.block's walk of every body as it runs with no grid
--]]

function Reference.block(Hulls: any, state: any, world: any): boolean
	if state.moveMode ~= "Walk" then
		return false
	end

	local settings: any = world.settings
	local reach: number = settings.radius + settings.radius
	local feet: vector = state.position
	local top: number = feet.y + Hulls.height(state, settings)

	for _, other: any in world.bodies do
		local at: vector = other.position
		if math.abs(at.x - feet.x) >= reach or math.abs(at.z - feet.z) >= reach then
			continue
		end

		if blocks(other, state) then
			local apart: boolean = at.y >= top or feet.y >= at.y + Hulls.height(other, settings)
			if not apart then
				return true
			end
		end
	end

	return false
end

-- The pair the box test's walk is testing, held here so separates reads it
local boxRight: vector = vector.zero
local boxUp: vector = vector.zero
local boxLook: vector = vector.zero
local boxHalf: vector = vector.zero
local hullHalf: vector = vector.zero
local offset: vector = vector.zero

--[[
    Whether the axis lx, ly, lz separates the pair being tested, their
    projections onto it apart or touching, and a zero axis separates nothing
--]]

local function separates(lx: number, ly: number, lz: number): boolean
	if lx == 0 and ly == 0 and lz == 0 then
		return false
	end

	local boxReach: number = boxHalf.x * math.abs(boxRight.x * lx + boxRight.y * ly + boxRight.z * lz)
		+ boxHalf.y * math.abs(boxUp.x * lx + boxUp.y * ly + boxUp.z * lz)
		+ boxHalf.z * math.abs(boxLook.x * lx + boxLook.y * ly + boxLook.z * lz)
	local hullReach: number = hullHalf.x * math.abs(lx) + hullHalf.y * math.abs(ly) + hullHalf.z * math.abs(lz)

	return math.abs(offset.x * lx + offset.y * ly + offset.z * lz) >= boxReach + hullReach
end

-- Whether an axis of the box crossed with the world's X, Y or Z separates the pair
local function crossSeparates(axis: vector): boolean
	return separates(0, axis.z, -axis.y) or separates(-axis.z, 0, axis.x) or separates(axis.y, -axis.x, 0)
end

--[[
    Hulls.overlaps's walk of every body as it runs with no grid
--]]

function Reference.overlaps(Hulls: any, box: any, world: any): boolean
	local size: vector = box.size
	local settings: any = world.settings
	local radius: number = settings.radius
	boxRight, boxUp, boxLook = box.right, box.up, box.look
	boxHalf = size / 2

	local reachX: number = boxHalf.x * math.abs(boxRight.x)
		+ boxHalf.y * math.abs(boxUp.x)
		+ boxHalf.z * math.abs(boxLook.x)
	local reachY: number = boxHalf.x * math.abs(boxRight.y)
		+ boxHalf.y * math.abs(boxUp.y)
		+ boxHalf.z * math.abs(boxLook.y)
	local reachZ: number = boxHalf.x * math.abs(boxRight.z)
		+ boxHalf.y * math.abs(boxUp.z)
		+ boxHalf.z * math.abs(boxLook.z)

	for _, other: any in world.bodies do
		if other.moveMode == "Walk" then
			local half: number = Hulls.height(other, settings) / 2
			local at: vector = other.position
			hullHalf = vector.create(radius, half, radius)
			offset = vector.create(at.x, at.y + half, at.z) - box.center

			local apart: boolean = math.abs(offset.x) >= reachX + radius
				or math.abs(offset.y) >= reachY + half
				or math.abs(offset.z) >= reachZ + radius
				or separates(boxRight.x, boxRight.y, boxRight.z)
				or separates(boxUp.x, boxUp.y, boxUp.z)
				or separates(boxLook.x, boxLook.y, boxLook.z)
				or crossSeparates(boxRight)
				or crossSeparates(boxUp)
				or crossSeparates(boxLook)

			if not apart then
				return true
			end
		end
	end

	return false
end

return Reference
