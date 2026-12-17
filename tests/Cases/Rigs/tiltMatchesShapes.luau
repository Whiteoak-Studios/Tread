--[[
    Looking past the shared table's hitShapes.bend, up or down and leaning,
    the drawn Waist turns a point over the waist to where the hit shapes put
    it, since both stop at the one limit
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes and implementProperty

local Environment = require("../../Environment")

local RIGS: string = "src/Client/Rigs/init.luau"
local STANCE: string = "src/Client/Rigs/Animate/Stance.luau"
local SHAPES: string = "src/Step/Shapes.luau"
local STATE: string = "src/Step/State.luau"
local RIG: string = "tests/Fixtures/Rigs/Rig.luau"
local EXAMPLE: string = "tests/Fixtures/Config/Example.luau"
local ANIMATE: string = "ReplicatedStorage.Packages.Tread.Client.Rigs.Animate" -- Where the pool requires it

local SLOT: number = 3
local BEND: number = 40 -- Degrees
local LEAN: number = 15 -- Degrees, to the right
local LOOKS: { number } = { 80, -80, 25 } -- Degrees of aim pitch, two past the limit and one inside it
local AHEAD: number = 0 -- A yaw that faces -Z, so the rig's own space is the world's
local NEAR: number = 1e-5 -- Both hold float32, so each rounds a little its own way

return function (): (boolean, string | nil)
	-- Lune's RunService has no PreSimulation and its Workspace no BulkMoveTo, which a drawn rig needs. Lune takes one
	-- registration of each a run, so a case that ran first may have made it
	pcall(roblox.implementProperty, "RunService", "PreSimulation", function (_: any): any
		return {
			Connect = function (_: any, _: () -> ()): any
				return { Disconnect = function (_: any) end }
			end,
		}
	end)
	pcall(roblox.implementMethod, "Workspace", "BulkMoveTo", function (_: any, parts: { any }, cframes: { any }, _: any)
		for index: number, part: any in parts do
			part.CFrame = cframes[index]
		end
	end)

	-- Lune loads no animation, so a stand-in for Animate keeps the drawn rig, whose tilt Tread's own Stance sets
	local drawn: any = { tracks = {} }
	local function nothing() end
	local Animate: { [string]: any } = {
		check = nothing,
		places = function (_: any, _: any): { any }
			return {}
		end,
		load = function (_: Model, _: any, _: any, _: any, _: any): any
			return drawn
		end,
		detail = nothing,
		pose = nothing,
		aim = Environment.load(STANCE).aim,
		plant = nothing,
		layer = nothing,
		stop = nothing,
		watch = nothing,
		markers = function (_: any): { string }
			return {}
		end,
		release = nothing,
	}

	local Rigs = Environment.load(RIGS, { [ANIMATE] = Animate })
	local Rig = Environment.load(RIG)
	local State = Environment.load(STATE)
	local Shapes = Environment.load(SHAPES)

	local hitShapes: any = Environment.load(EXAMPLE).shared().hitShapes
	hitShapes.bend = BEND

	local stand: any = hitShapes.Stand
	local shapes: any = Shapes.cross(stand, hitShapes.bend)
	local placed: any = Shapes.cross(stand)
	local rest: any = stand.zones.head.to

	local world: any = { collision = Rig.collision(), hitShapes = hitShapes }
	local rigs = Rigs.new(Rig.settings({}), Rig.drawDistance, Rig.collision(), world)
	rigs:checkout(SLOT, {})

	local state = State.new()
	state.mode = "Ground"
	state.lean = LEAN
	state.facing = AHEAD

	for _, look: number in LOOKS do
		rigs:pose(SLOT, state, Rig.lod.full / 2, math.rad(look))
		Shapes.place(shapes, placed, vector.zero, AHEAD, LEAN, math.rad(look))

		local turned: any = drawn.tilt * roblox.Vector3.new(rest.X, rest.Y - stand.waist, rest.Z)
		local head: vector = vector.create(turned.X, turned.Y + stand.waist, turned.Z)
		local tested: vector = placed.zones.head.to
		if vector.magnitude(head - tested) > NEAR then
			return false, `Looking {look}°, the Waist put the head's top at {head} and the hit shapes at {tested}`
		end
	end

	rigs:destroy()

	return true, nil
end
