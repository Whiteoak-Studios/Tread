--[[
    Two sides alike for the anti-ESP cases that run one against its twin:
    each a harness of the same bodies and viewers over one wall, the seeded
    generator both draw from, and a check that both cast the same rays
--]]

--!strict
local Environment = require("../../Environment")

local HARNESS: string = "tests/Fixtures/AntiEsp/Harness.luau"
local MULTIPLIER: number = 16807 -- Park and Miller's generator
local MODULUS: number = 2147483647

-- What the wall answers: no ray blocked, every ray blocked, or some by where they end
local OPEN: number = 0
local SOLID: number = 1
local PATTERN: number = 2 -- As is any mode past it
local OFFSETS: number = 5

-- Each body by its name and kind, where it starts, and whether it is a viewer
export type Body = {
	name: string,
	kind: string,
	at: vector,
	sees: boolean,
}

-- One harness and the bodies and viewers it holds, built the same on both sides
export type Side = {
	harness: any,
	AntiEsp: any,
	Slots: any,
	viewers: { any },
	viewerOf: { [number]: any }, -- Each body's viewer by its slot, for those that see
	slots: { [string]: number },
	fresh: number?, -- A body a case makes once the side is built, once it is
}

-- The wall both sides cast against, and the mode and pattern offset a case sets it to before a slice
export type Walls = {
	mode: number,
	offset: number,
	wall: (origin: vector, direction: vector) -> boolean,
}

local Twins = {}

Twins.open = OPEN
Twins.solid = SOLID
Twins.pattern = PATTERN
Twins.offsets = OFFSETS

--[[
    Park and Miller's generator started from a seed, any whole number from
    1 below its modulus: each call its next draw, a whole number from 0 up
    to below count
--]]

function Twins.generator(seed: number): (count: number) -> number
	local value: number = seed

	return function (count: number): number
		value = value * MULTIPLIER % MODULUS

		return value % count
	end
end

--[[
    Every ray's origin and end the same and in the same order
--]]

function Twins.sameRays(rays: { any }, others: { any }): boolean
	if #rays ~= #others then
		return false
	end

	for index: number, ray: any in rays do
		local other: any = others[index]
		if ray.origin ~= other.origin or ray.to ~= other.to then
			return false
		end
	end

	return true
end

--[[
    A wall that is open until a case sets its mode: solid blocks every ray,
    and the pattern blocks each ray whose end the offset puts off it
--]]

function Twins.walls(): Walls
	local walls: Walls

	--[[
	    Whether a ray from an origin along a direction meets the wall, by the
	    mode and offset the case last set
	--]]

	local function wall(origin: vector, direction: vector): boolean
		if walls.mode == OPEN then
			return false
		elseif walls.mode == SOLID then
			return true
		end

		local finish: vector = origin + direction

		return (math.floor(finish.x) + math.floor(finish.y * 4) + math.floor(finish.z) + walls.offset) % OFFSETS ~= 0
	end

	walls = {
		mode = OPEN,
		offset = 0,
		wall = wall,
	}

	return walls
end

--[[
    One side: a harness over the walls with a case's lying share, each body
    in a slot of its own, a viewer for each that sees, then the eye
--]]

function Twins.side(bodies: { Body }, walls: Walls, lyingShare: number): Side
	local Harness: any = Environment.load(HARNESS)
	local harness: any = Harness.new(function (_: any, server: any)
		server.antiEsp.lyingShare = lyingShare
	end)
	harness.wall = walls.wall

	local built: Side = {
		harness = harness,
		AntiEsp = Harness.AntiEsp,
		Slots = Harness.Slots,
		viewers = {},
		viewerOf = {},
		slots = {},
		fresh = nil,
	}

	for _, body: Body in bodies do
		local slot: number = harness:body(body.kind, body.at)
		built.slots[body.name] = slot

		if body.sees then
			local viewer: any = harness:viewer(body.name, slot)
			table.insert(built.viewers, viewer)
			built.viewerOf[slot] = viewer
		end
	end

	table.insert(built.viewers, harness:viewer("Eye", nil))

	return built
end

return Twins
