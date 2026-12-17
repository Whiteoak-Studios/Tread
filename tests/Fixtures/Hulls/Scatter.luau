--[[
    The hull grid case's scatter, drawn from the stream the case seeds: its
    bodies placed about its sweep and moved between its rounds, the moves it
    sweeps and the turned boxes it tests
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Packages.Tread.Constants)
local Hulls = require(ReplicatedStorage.Packages.Tread.Step.Hulls)

local QUANTUM: number = Constants.POSITION_QUANTUM
local SKIN: number = Constants.SKIN
local NEAR_CELLS: number = 3 -- Cells either way of the start that a body placed near it lies within
local LINE_CELLS: number = 2 -- Cells either way of a coordinate's own that the cell line it is put on lies within
local FAR: number = 200 -- Studs either way of the start that a far body lies within, and a far move goes
local SPREAD: number = 3 -- Studs past the bounds that a body placed about them may lie
local INSIDE: number = 0.95 -- The share of the box's half width a tied body lies within across the move
local EVEN: number = 0.5 -- A coin flip's share

-- The shares of placements: at another's exact place, tied with another along the move, on the move's path, at the
-- bounds, on a cell's edge, near the start, and the rest far
local TWIN: number = 0.08
local TIED: number = 0.22
local ON_PATH: number = 0.45
local AT_BOUND: number = 0.55
local ON_EDGE: number = 0.72
local NEAR: number = 0.92
local EDGE_AXIS: number = 0.7 -- The share of a body on an edge whose each axis lies on a cell line
local GRAZE_X: number = 0.2 -- The shares of those on the path moved to a bound on X, then on Z, then to cell lines
local GRAZE_Z: number = 0.4
local SNAP: number = 0.7

-- Between the rounds: the share of bodies moved, then the shares of the moves, a nudge across cell lines, onto a
-- cell's edge, far, onto another's place and the rest anywhere a placement puts a body, and the share whose posture
-- and modes change
local MOVED: number = 0.4
local NUDGE: number = 0.3
local TO_EDGE: number = 0.5
local TO_FAR: number = 0.65
local TO_TWIN: number = 0.8
local RESTYLED: number = 0.2

-- How far inside or outside a line a body placed on one lies
local EDGES: { number } = { 0, QUANTUM / 4, QUANTUM / 2, QUANTUM, SKIN / 2, SKIN, 2 * SKIN }

-- Downed covers a sleeper too, which lies Downed and walking
local POSTURES: { string } = { "Stand", "Crouch", "Downed" }
local MODES: { string } = { "Ground", "Air", "Swim" }
local MOVE_MODES: { string } = { "Walk", "Walk", "Walk", "Walk", "Noclip", "Parked" }

-- What a case's scatter places bodies about, and the lists it fills
type Layout = {
	settings: any,
	start: vector, -- The moving body's feet
	center: vector, -- The swept box's center at the start
	size: vector,
	kind: string, -- The move's kind, along whose axis a tie is copied
	direction: vector,
	halfX: number, -- Half the box on X and on Z, the hull radius added
	halfZ: number,
	lowX: number, -- The sweep's bounds on X and on Z
	highX: number,
	lowZ: number,
	highZ: number,
	cell: number, -- The grid's cell, as Hulls.createGrid sizes it
	edged: { [any]: boolean }, -- The bodies on cell lines
	others: { any }, -- The bodies placed before the sweep
	onPath: { any }, -- Those on the move's path, which twins and ties copy so the sweep meets them
}

local Scatter = {}

--[[
    A number drawn between low and high, each as likely as any other
--]]

local function between(low: number, high: number): number
	return low + (high - low) * math.random()
end
Scatter.between = between

--[[
    One entry of a list, each as likely as any other
--]]

local function pick<T>(list: { T }): T
	return list[math.random(#list)]
end
Scatter.pick = pick

-- A line moved inside or outside itself by one of the edges
local function edge(line: number): number
	local away: number = pick(EDGES)
	if math.random() < EVEN then
		away = -away
	end

	return line + away
end

-- A coordinate on a cell line within a few cells of where it starts
local function onCell(start: number, cell: number): number
	return edge((math.floor(start / cell) + math.random(-LINE_CELLS, LINE_CELLS)) * cell)
end

--[[
    A move of one kind, each axis it runs on up to reach either way
--]]

function Scatter.move(kind: string, reach: number): vector
	if kind == "level" then
		return vector.create(between(-reach, reach), 0, between(-reach, reach))
	elseif kind == "down" then
		return vector.create(0, -between(0, reach), 0)
	elseif kind == "up" then
		return vector.create(0, between(0, reach), 0)
	elseif kind == "diagonal" then
		return vector.create(between(-reach, reach), between(-reach, reach), between(-reach, reach))
	elseif kind == "x" then
		return vector.create(between(-reach, reach), 0, 0)
	elseif kind == "z" then
		return vector.create(0, 0, between(-reach, reach))
	end

	return vector.zero
end

--[[
    A box turned by a random rotation, its axes the columns of a unit
    quaternion's matrix
--]]

function Scatter.turned(center: vector, size: vector): { [string]: vector }
	local w: number, x: number, y: number, z: number = between(-1, 1), between(-1, 1), between(-1, 1), between(-1, 1)
	local length: number = math.sqrt(w * w + x * x + y * y + z * z)
	w, x, y, z = w / length, x / length, y / length, z / length

	return {
		center = center,
		right = vector.create(1 - 2 * (y * y + z * z), 2 * (x * y + w * z), 2 * (x * z - w * y)),
		up = vector.create(2 * (x * y - w * z), 1 - 2 * (x * x + z * z), 2 * (y * z + w * x)),
		look = vector.create(2 * (x * z + w * y), 2 * (y * z - w * x), 1 - 2 * (x * x + y * y)),
		size = size,
	}
end

--[[
    Draws a body's posture, mode and move mode afresh
--]]

local function restyle(other: any)
	other.posture = pick(POSTURES)
	other.mode = pick(MODES)
	other.moveMode = pick(MOVE_MODES)
end
Scatter.restyle = restyle

--[[
    One body's place about a case's sweep: the kinds the shares above give,
    each body on the move's path and on a cell line noted in the layout
--]]

local function place(layout: Layout, other: any)
	local settings: any = layout.settings
	local start: vector = layout.start
	local center: vector = layout.center
	local size: vector = layout.size
	local kind: string = layout.kind
	local direction: vector = layout.direction
	local halfX: number = layout.halfX
	local halfZ: number = layout.halfZ
	local lowX: number = layout.lowX
	local highX: number = layout.highX
	local lowZ: number = layout.lowZ
	local highZ: number = layout.highZ
	local cell: number = layout.cell
	local edged: { [any]: boolean } = layout.edged
	local others: { any } = layout.others
	local onPath: { any } = layout.onPath

	local height: number = Hulls.height(other, settings)
	local roll: number = math.random()
	local copied: { any } = #onPath > 0 and onPath or others

	if #copied > 0 and roll < TWIN then
		other.position = pick(copied).position
	elseif #copied > 0 and roll < TIED then
		-- Another's place along the move's one axis, and inside the box across it, so it enters at the same share
		local twin: vector = pick(copied).position
		local acrossX: number = center.x + between(-halfX, halfX) * INSIDE
		local acrossZ: number = center.z + between(-halfZ, halfZ) * INSIDE
		if kind == "x" then
			other.position = vector.create(twin.x, twin.y, acrossZ)
		elseif kind == "z" then
			other.position = vector.create(acrossX, twin.y, twin.z)
		else
			other.position = vector.create(acrossX, twin.y, acrossZ)
		end
	elseif roll < ON_PATH then
		local along: vector = center + direction * math.random()
		local reachY: number = (size.y + height) / 2
		local x: number = along.x + between(-halfX, halfX)
		local y: number = along.y - height / 2 + between(-reachY, reachY)
		local z: number = along.z + between(-halfZ, halfZ)

		local side: number = math.random()
		if side < GRAZE_X then
			x = edge(math.random() < EVEN and lowX or highX)
		elseif side < GRAZE_Z then
			z = edge(math.random() < EVEN and lowZ or highZ)
		elseif side < SNAP then
			x = edge(math.round(x / cell) * cell)
			z = edge(math.round(z / cell) * cell)
			edged[other] = true
		end

		other.position = vector.create(x, y, z)
		table.insert(onPath, other)
	elseif roll < AT_BOUND then
		local x: number = between(lowX - SPREAD, highX + SPREAD)
		local z: number = between(lowZ - SPREAD, highZ + SPREAD)
		if math.random() < EVEN then
			x = edge(math.random() < EVEN and lowX or highX)
		else
			z = edge(math.random() < EVEN and lowZ or highZ)
		end

		other.position = vector.create(x, center.y - height / 2 + between(-height, height), z)
	elseif roll < ON_EDGE then
		local x: number = start.x + between(-NEAR_CELLS, NEAR_CELLS) * cell
		local z: number = start.z + between(-NEAR_CELLS, NEAR_CELLS) * cell
		if math.random() < EDGE_AXIS then
			x = onCell(start.x, cell)
		end

		if math.random() < EDGE_AXIS then
			z = onCell(start.z, cell)
		end

		other.position = vector.create(x, start.y + between(-height, height), z)
		edged[other] = true
	elseif roll < NEAR then
		local x: number = start.x + between(-NEAR_CELLS, NEAR_CELLS) * cell
		local z: number = start.z + between(-NEAR_CELLS, NEAR_CELLS) * cell
		other.position = vector.create(x, start.y + between(-height, height), z)
	else
		local x: number = start.x + between(-FAR, FAR)
		local z: number = start.z + between(-FAR, FAR)
		other.position = vector.create(x, start.y + between(-height, height), z)
	end
end
Scatter.place = place

--[[
    Moves some of a list's bodies outside a step, as a teleport, a spawn's
    depenetration or a mode change moves them, and gives those it moved
--]]

function Scatter.displace(layout: Layout, bodies: { any }): { any }
	local start: vector = layout.start
	local cell: number = layout.cell
	local edged: { [any]: boolean } = layout.edged

	local moved: { any } = {}
	for _, other: any in bodies do
		if math.random() >= MOVED then
			continue
		end

		local at: vector = other.position
		local roll: number = math.random()
		if roll < NUDGE then
			other.position = at + vector.create(between(-cell, cell), 0, between(-cell, cell))
		elseif roll < TO_EDGE then
			other.position = vector.create(onCell(at.x, cell), at.y, onCell(at.z, cell))
			edged[other] = true
		elseif roll < TO_FAR then
			other.position = start + vector.create(between(-FAR, FAR), 0, between(-FAR, FAR))
		elseif roll < TO_TWIN then
			other.position = pick(bodies).position
		else
			place(layout, other)
		end

		if math.random() < RESTYLED then
			restyle(other)
		end

		table.insert(moved, other)
	end

	return moved
end

return Scatter
