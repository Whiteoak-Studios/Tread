--[[
    Collide-and-slide's sweep and its scratch: the hull's cast against the
    world and the other live hulls, the slide along what it meets, and a
    grounded body's walk and an airborne body's fall
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Constants)
local Hulls = require(script.Parent.Parent.Hulls)
local Math = require(script.Parent.Parent.Math)
local Scratch = require(script.Parent.Parent.Scratch)
local State = require(script.Parent.Parent.State)

local SKIN: number = Constants.SKIN
local MAX_BUMPS: number = Constants.MAX_BUMPS
local MIN_MOVE: number = Constants.POSITION_QUANTUM -- A move shorter than one quantum is dropped instead of cast
local SKINS: number = Constants.SKINS
local HALF_SKIN: number = SKIN / 2 -- Ground a step-up lands on closer than this was pressed into, not climbed
local CAST_REACH: number = Constants.CAST_REACH
local MIN_CREASE: number = Constants.MIN_CREASE
local AIR: Enum.Material = Enum.Material.Air -- The ground's material off the ground, or on another body's hull

type Hit = State.Hit
type Settings = State.Settings
type State = State.State
type World = State.World

local Sweep = {}

-- The body a move is moving, in numbers, loaded from its state and written back
local px: number, py: number, pz: number = 0, 0, 0
local vx: number, vy: number, vz: number = 0, 0, 0
local blocked: boolean = false -- Whether a slide met a surface too steep to walk that a step up might clear
local stepTop: number = 0 -- The highest hull top a step up from where the walk started can clear

-- The last cast's hit, in numbers, and the body whose hull it met, if any
local hitDistance: number = 0
local hitNormalX: number, hitNormalY: number, hitNormalZ: number = 0, 0, 0
local hitMaterial: Enum.Material = AIR
local hitBody: State? = nil

--[[
    The cast boundary: sweeps the hull from its center by a move against the
    world's geometry and the other live hulls, and keeps the nearer hit
--]]

local function cast(
	state: State,
	world: World,
	size: vector,
	centerX: number,
	centerY: number,
	centerZ: number,
	moveX: number,
	moveY: number,
	moveZ: number
): boolean
	local center: vector = vector.create(centerX, centerY, centerZ)
	local direction: vector = vector.create(moveX, moveY, moveZ)
	local found: Hit? = world.collision.sweep(center, size, direction)
	local hullDistance: number, hullNormal: vector, hullBody: State? =
		Hulls.sweep(state, center, size, direction, world)

	if found and found.distance <= hullDistance then
		local normal: vector = found.normal
		hitDistance = found.distance
		hitNormalX, hitNormalY, hitNormalZ = normal.x, normal.y, normal.z
		hitMaterial = found.material
		hitBody = nil

		return true
	elseif hullBody then
		hitDistance = hullDistance
		hitNormalX, hitNormalY, hitNormalZ = hullNormal.x, hullNormal.y, hullNormal.z
		hitMaterial = AIR
		hitBody = hullBody

		return true
	end

	return false
end

--[[
    How far along the last cast the body may go and keep a whole skin to the
    surface it hit, measured along that surface's normal, from the cosine of
    its approach. A cast that met a surface it is not moving toward holds
--]]

local function stopAt(facing: number): number
	if facing <= 0 then
		return 0
	end

	return math.max(hitDistance - SKIN / facing, 0)
end

--[[
    Sets the state's ground from the last cast, which found it, or clears it
--]]

local function setGround(state: State, found: boolean)
	state.grounded = found

	if found then
		state.groundNormal = vector.create(hitNormalX, hitNormalY, hitNormalZ)
		state.groundMaterial = hitMaterial
	else
		state.groundNormal = vector.zero
		state.groundMaterial = AIR
	end
end

--[[
    OwnerState carries the grounded bit only. The first step from a
    correction may need its slope before a slide moves. Read the same
    support as the ground snap without moving the quantized feet
--]]

function Sweep.support(state: State, world: World)
	local settings: Settings = world.settings
	local feet: vector = state.position
	local height: number = Hulls.height(state, settings)
	local width: number = settings.radius + settings.radius
	local size: vector = vector.create(width, height, width)
	local reach: number = settings.stepHeight + SKINS

	if
		cast(state, world, size, feet.x, feet.y + height / 2, feet.z, 0, -reach, 0)
		and hitNormalY >= settings.standable
	then
		setGround(state, true)
	end
end

--[[
    Collide-and-slide: moves the body by a move in up to the bump cap's hits,
    each stopping it a skin short of the surface along its normal and sliding
    the rest, and the velocity, along it, or along the crease where two
    surfaces meet. A level move takes a surface too steep to walk as a wall
--]]

local function slide(
	state: State,
	world: World,
	moveX: number,
	moveY: number,
	moveZ: number,
	size: vector,
	half: number,
	level: boolean
)
	local walkable: number = world.settings.walkable
	local planes: number = 0
	local previousX: number, previousY: number, previousZ: number = 0, 0, 0
	local olderX: number, olderY: number, olderZ: number = 0, 0, 0

	for _ = 1, MAX_BUMPS do
		local length: number = math.sqrt(moveX * moveX + moveY * moveY + moveZ * moveZ)
		if length < MIN_MOVE then
			return
		end

		-- The cast reaches past the move, so a surface the move would end under a skin from stops it too
		local stretch: number = (length + CAST_REACH) / length
		local hit: boolean =
			cast(state, world, size, px, py + half, pz, moveX * stretch, moveY * stretch, moveZ * stretch)
		local facing: number = 0
		local travel: number = length

		if hit then
			facing = -(moveX * hitNormalX + moveY * hitNormalY + moveZ * hitNormalZ) / length
			travel = stopAt(facing)
		end

		-- Free when it ends a skin or more from what lies past it, or past a surface it is not moving toward
		if not hit or travel >= length or (facing <= 0 and hitDistance > length) then
			px += moveX
			py += moveY
			pz += moveZ

			return
		end

		local normalX: number, normalY: number, normalZ: number = hitNormalX, hitNormalY, hitNormalZ

		-- At a direct approach the facing is the sine of the incline. A graze has less motion into the face
		if level and not hitBody and normalY >= 0 and normalY < world.slideNormal and facing > world.slideFacing then
			Scratch.steep = true
		end

		if normalY < walkable then
			-- A hull whose top is past a step's reach is never cleared by one, so only the rest call for the step up
			local body: State? = hitBody
			if not body or body.position.y + Hulls.height(body, world.settings) <= stepTop then
				blocked = true
			end

			-- Seen from the ground, a surface too steep to walk is a wall
			local flat: number = math.sqrt(normalX * normalX + normalZ * normalZ)
			if level and flat > MIN_CREASE then
				normalX /= flat
				normalY = 0
				normalZ /= flat
			end
		end

		-- Stop a skin short of the surface, then slide what is left of the move, and the velocity, along it
		local share: number = travel / length
		local left: number = 1 - share

		px += moveX * share
		py += moveY * share
		pz += moveZ * share
		moveX *= left
		moveY *= left
		moveZ *= left

		local into: number = moveX * normalX + moveY * normalY + moveZ * normalZ
		if into < 0 then
			moveX -= normalX * into
			moveY -= normalY * into
			moveZ -= normalZ * into
		end

		local velocityInto: number = vx * normalX + vy * normalY + vz * normalZ
		if velocityInto < 0 then
			vx -= normalX * velocityInto
			vy -= normalY * velocityInto
			vz -= normalZ * velocityInto
		end

		planes += 1

		-- Sliding back into the surface before means a crease, so the move runs along the line they meet on
		if planes > 1 and moveX * previousX + moveY * previousY + moveZ * previousZ < 0 then
			local creaseX: number = previousY * normalZ - previousZ * normalY
			local creaseY: number = previousZ * normalX - previousX * normalZ
			local creaseZ: number = previousX * normalY - previousY * normalX
			local creaseSquared: number = creaseX * creaseX + creaseY * creaseY + creaseZ * creaseZ

			if creaseSquared < MIN_CREASE * MIN_CREASE then
				return
			end

			local along: number = (moveX * creaseX + moveY * creaseY + moveZ * creaseZ) / creaseSquared
			moveX = creaseX * along
			moveY = creaseY * along
			moveZ = creaseZ * along
		end

		-- Boxed in by three surfaces, it goes no farther
		if planes > 2 and moveX * olderX + moveY * olderY + moveZ * olderZ < 0 then
			return
		end

		olderX, olderY, olderZ = previousX, previousY, previousZ
		previousX, previousY, previousZ = normalX, normalY, normalZ
	end
end

--[[
    A grounded body's move: a level slide, and when a surface too steep to
    walk stopped it, the world's or a hull a step's height can clear, the
    same slide a step's height up and back down onto walkable ground, kept
    when it got farther. Then the ground snap follows the ground down a
    step's height, or the body leaves the ground
--]]

local function walk(state: State, world: World, moveX: number, moveZ: number, size: vector, half: number): State?
	local settings: Settings = world.settings
	local startX: number, startY: number, startZ: number = px, py, pz
	local startVX: number, startVY: number, startVZ: number = vx, vy, vz

	blocked = false
	local previous: boolean = Scratch.steep
	stepTop = py + settings.stepHeight
	slide(state, world, moveX, 0, moveZ, size, half, true)

	if blocked and settings.stepHeight > 0 then
		-- A step which clears a riser discards that contact with the plain path
		local plainSteep: boolean = Scratch.steep
		Scratch.steep = previous
		local plainX: number, plainY: number, plainZ: number = px, py, pz
		local plainVX: number, plainVY: number, plainVZ: number = vx, vy, vz
		local plainReach: number = (plainX - startX) * (plainX - startX) + (plainZ - startZ) * (plainZ - startZ)
		px, py, pz = startX, startY, startZ
		vx, vy, vz = startVX, startVY, startVZ

		-- Up by a step's height, short of any ceiling, then the same slide
		local lift: number = settings.stepHeight
		if cast(state, world, size, px, py + half, pz, 0, lift, 0) then
			lift = stopAt(-hitNormalY)
		end

		py += lift
		slide(state, world, moveX, 0, moveZ, size, half, true)

		-- A landing under half a skin down means a cast up there missed a shallow contact and the hull is already in
		local stepped: boolean = false
		local landing: boolean = cast(state, world, size, px, py + half, pz, 0, -(lift + SKINS), 0)
		if landing and hitNormalY >= settings.walkable and hitDistance * hitNormalY >= HALF_SKIN then
			py -= stopAt(hitNormalY)
			stepped = (px - startX) * (px - startX) + (pz - startZ) * (pz - startZ) > plainReach
		end

		if not stepped then
			Scratch.steep = plainSteep
			px, py, pz = plainX, plainY, plainZ
			vx, vy, vz = plainVX, plainVY, plainVZ
		end
	end

	local reach: number = settings.stepHeight + SKINS
	-- Sample the rounded feet in a hold or slide so replay gets the same side of a seam.
	local rounded: boolean = state.mode == "Slide" or (state.posture == "Crouch" and state.strideTicks > 0)
	local x: number = if rounded then Math.quantize(px) else px
	local z: number = if rounded then Math.quantize(pz) else pz

	if cast(state, world, size, x, py + half, z, 0, -reach, 0) and hitNormalY >= settings.standable then
		py -= stopAt(hitNormalY)
		setGround(state, true)

		return hitBody
	end

	setGround(state, false)

	return nil
end

--[[
    An airborne body's move: a slide along every surface it meets, then the
    ground probe, which lands a body moving down on ground it stands on
    within a skin or two under it
--]]

local function fall(
	state: State,
	world: World,
	moveX: number,
	moveY: number,
	moveZ: number,
	size: vector,
	half: number
): State?
	slide(state, world, moveX, moveY, moveZ, size, half, false)

	local probed: boolean = moveY <= 0 and cast(state, world, size, px, py + half, pz, 0, -SKINS, 0)
	if probed and hitNormalY >= world.settings.standable then
		py -= stopAt(hitNormalY)
		vy = math.max(vy, 0)
		setGround(state, true)

		return hitBody
	end

	setGround(state, false)

	return nil
end

--[[
    Sweeps a body of the given hull size by delta: loads its feet and
    velocity into the scratch, walks it on the ground or lets it fall in
    the air, writes both back, and gives back the body whose hull top it
    ends standing on. Its ground is written by the walk or the fall
--]]

function Sweep.run(state: State, world: World, delta: vector, size: vector, half: number): State?
	local feet: vector = state.position
	local velocity: vector = state.velocity
	px, py, pz = feet.x, feet.y, feet.z
	vx, vy, vz = velocity.x, velocity.y, velocity.z

	local standingOn: State?
	if state.grounded then
		standingOn = walk(state, world, delta.x, delta.z, size, half)
	else
		standingOn = fall(state, world, delta.x, delta.y, delta.z, size, half)
	end

	state.position = vector.create(px, py, pz)
	state.velocity = vector.create(vx, vy, vz)

	return standingOn
end

return Sweep
