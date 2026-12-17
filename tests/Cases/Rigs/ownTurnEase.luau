--[[
    With smoothing.turn set, the owner's world rig and first-person copy
    turn toward the facing on the shortest arc, trailing it by exp(-turn ×
    dt) of the gap on a stepped clock, while every other rig turns at once,
    and a turn of 0 draws the owner's facing as it is
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes, implementProperty and implementMethod

local Environment = require("../../Environment")

local RIGS: string = "src/Client/Rigs/init.luau"
local RIG: string = "tests/Fixtures/Rigs/Rig.luau"
local STATE: string = "src/Step/State.luau"
local ANIMATE: string = "ReplicatedStorage.Packages.Tread.Client.Rigs.Animate" -- Where the pool requires it

local OWN: number = 9
local OTHER: number = 3
local DISTANCE: number = 4
local TURN: number = 20 -- The ease's rate a second
local STEP: number = 0.05 -- Seconds the stand-in clock moves between poses
local FACING: number = 1 -- Radians the body turns to from 0
local BACK_ROUND: number = 0.4 -- Radians the second turn goes back, given a whole turn round
local TOLERANCE: number = 1e-5 -- Radians, since a CFrame holds 32-bit floats

-- Lune's os with a clock the case moves
local Now: number = 0
local function steppedOs(): any
	local stood: any = table.clone(os)
	stood.clock = function (): number
		return Now
	end

	return stood
end

-- A rig root's facing, from its look vector (-sin, 0, -cos)
local function facingOf(rig: any): number
	local look: any = rig.PrimaryPart.CFrame.LookVector
	return math.atan2(-look.X, -look.Z)
end

-- How far apart two facings are the shorter way round
local function apart(a: number, b: number): number
	return math.abs((a - b + math.pi) % (2 * math.pi) - math.pi)
end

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

	-- Lune loads no animation, so Animate's stand-in plays nothing
	local function nothing() end
	local Animate: { [string]: any } = {
		check = nothing,
		places = function (_: any, _: any): { any }
			return {}
		end,
		load = function (rig: Model, _: any, _: any, _: any, _: any): any
			return { rig = rig, tracks = {} }
		end,
		detail = nothing,
		pose = nothing,
		aim = nothing,
		plant = nothing,
		layer = nothing,
		stop = nothing,
		watch = nothing,
		markers = function (_: any): { string }
			return {}
		end,
		release = nothing,
	}

	local Rigs = Environment.load(RIGS, { [ANIMATE] = Animate }, { globals = { os = steppedOs() } })
	local Rig = Environment.load(RIG)
	local State = Environment.load(STATE)

	local state = State.new()
	state.position = vector.create(10, 2, -5)
	state.mode = "Ground"

	-- Poses the owner and the other rig at a facing, the clock moved on first, and ends the frame
	local function turn(rigs: any, facing: number, step: number)
		Now += step
		state.facing = facing
		rigs:pose(OWN, state, DISTANCE, 0)
		rigs:pose(OTHER, state, DISTANCE, 0)
		rigs:frame()
	end

	local calls: { any } = {}
	local settings: any = Rig.settings(calls)
	settings.smoothing = { turn = TURN }
	local rigs = Rigs.new(settings, Rig.drawDistance, Rig.collision())

	local world: any = rigs:checkout(OWN, {}, true)
	local copy: any = calls[2].rig
	local other: any = rigs:checkout(OTHER, {})

	-- 1) The first pose draws the facing as it is, and the next trails it by exp(-turn × dt) of the turn
	turn(rigs, 0, 0)
	turn(rigs, FACING, STEP)

	local trail: number = math.exp(-TURN * STEP)
	local eased: number = FACING - FACING * trail
	for name: string, rig: any in { ["world rig"] = world, ["copy"] = copy } do
		local drawn: number = facingOf(rig)
		if apart(drawn, eased) > TOLERANCE then
			return false, `The owner's {name} faced {drawn} a step after turning to {FACING}, not {eased}`
		end
	end

	if apart(facingOf(other), FACING) > TOLERANCE then
		return false, `Another rig faced {facingOf(other)} after turning to {FACING}, not the facing itself`
	end

	-- 2) A turn back set a whole turn round goes the short way
	local back: number = eased - BACK_ROUND + 2 * math.pi
	turn(rigs, back, STEP)
	local shortWay: number = eased - BACK_ROUND * (1 - trail)
	if apart(facingOf(world), shortWay) > TOLERANCE then
		return false,
			`Turned {BACK_ROUND} back a whole turn round, the owner's rig faced {facingOf(world)}, not {shortWay}`
	end

	rigs:destroy()

	-- 3) A turn of 0 draws the owner's facing as it is
	local offCalls: { any } = {}
	local offSettings: any = Rig.settings(offCalls)
	offSettings.smoothing = { turn = 0 }
	local off = Rigs.new(offSettings, Rig.drawDistance, Rig.collision())
	local offWorld: any = off:checkout(OWN, {}, true)
	local offCopy: any = offCalls[2].rig
	off:checkout(OTHER, {})

	turn(off, 0, 0)
	turn(off, FACING, STEP)
	if apart(facingOf(offWorld), FACING) > TOLERANCE or apart(facingOf(offCopy), FACING) > TOLERANCE then
		return false,
			`With a turn of 0 the owner's rigs faced {facingOf(offWorld)} and {facingOf(offCopy)}, not {FACING}`
	end

	off:destroy()

	return true, nil
end
