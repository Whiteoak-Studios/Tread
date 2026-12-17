--[[
    Under the world's hitShapes.bend the Waist takes the aim pitch held to it
    either way, a recoil kick added after the hold, and the Neck its head
    offset alone, while with no limit the Waist takes the whole pitch
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out implementProperty and implementMethod

local Environment = require("../../Environment")

local RIGS: string = "src/Client/Rigs/init.luau"
local RIG: string = "tests/Fixtures/Rigs/Rig.luau"
local STATE: string = "src/Step/State.luau"
local ANIMATE: string = "ReplicatedStorage.Packages.Tread.Client.Rigs.Animate" -- Where the pool requires it

local SLOT: number = 3
local KICKED: number = 5
local BEND: number = 40 -- Degrees, Frontier Zero's
local LOOK: number = 85 -- Degrees of aim pitch, past the bend
local KICK_PITCH: number = 0.1 -- Radians
local KICK_DURATION: number = 1 -- Seconds, which the stand-in clock never moves into
local HEAD_PITCH: number = -0.3 -- Radians of head offset, which the Neck takes whatever the aim

-- What the layer was last handed for one rig: the Waist's pitch and the Neck's
type Aimed = { pitch: number, headPitch: number }

-- Lune's os with a clock that never moves, so a kick stands at its whole size
local function stoppedOs(): any
	local stood: any = table.clone(os)
	stood.clock = function (): number
		return 0
	end

	return stood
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

	-- Lune loads no animation, so a stand-in for Animate writes down what each drawn rig's layer is handed
	local aimed: { [any]: Aimed } = {}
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
		aim = function (animated: any, pitch: number, _: number, _: number, _: number, headPitch: number)
			aimed[animated.rig] = { pitch = pitch, headPitch = headPitch }
		end,
		plant = nothing,
		layer = nothing,
		stop = nothing,
		watch = nothing,
		markers = function (_: any): { string }
			return {}
		end,
		release = nothing,
	}

	local Rigs = Environment.load(RIGS, { [ANIMATE] = Animate }, { globals = { os = stoppedOs() } })
	local Rig = Environment.load(RIG)
	local State = Environment.load(STATE)

	local state = State.new()
	state.mode = "Ground"

	local lod: any = Rig.lod
	local near: number = lod.full / 2
	local middle: number = (lod.full + lod.aim) / 2 -- Showing the aim, not drawn in full

	-- Whether a rig's layer took the Waist's and the Neck's pitch given, and why not
	local function took(rig: any, pitch: number, headPitch: number): string?
		local got: Aimed? = aimed[rig]
		if got == nil then
			return "its layer was handed nothing"
		elseif got.pitch ~= pitch or got.headPitch ~= headPitch then
			return `the Waist took {got.pitch} and the Neck {got.headPitch}, not {pitch} and {headPitch}`
		end

		return nil
	end

	local world: any = { collision = Rig.collision(), hitShapes = { bend = BEND } }
	local rigs = Rigs.new(Rig.settings({}), Rig.drawDistance, Rig.collision(), world)
	local rig: any = rigs:checkout(SLOT, {})
	local kicked: any = rigs:checkout(KICKED, {})

	-- 1) Up and down, the Waist bends to the limit and the pitch past it is dropped, the Neck at its head offset
	rigs:pose(SLOT, state, near, math.rad(LOOK))
	local problem: string? = took(rig, math.rad(BEND), 0)
	if problem then
		return false, `Looking {LOOK}° up within lod.full, {problem}`
	end

	rigs:turn(SLOT, 0, HEAD_PITCH)
	rigs:pose(SLOT, state, near, -math.rad(LOOK))
	problem = took(rig, -math.rad(BEND), HEAD_PITCH)
	if problem then
		return false, `Looking {LOOK}° down within lod.full with its head offset, {problem}`
	end

	-- 2) Past lod.full the Neck takes nothing, and the Waist still holds to the limit
	rigs:pose(SLOT, state, middle, math.rad(LOOK))
	problem = took(rig, math.rad(BEND), 0)
	if problem then
		return false, `Looking {LOOK}° up past lod.full, {problem}`
	end

	-- 3) A kick adds to the pitch held, so it shows past the limit
	rigs:pose(KICKED, state, near, math.rad(LOOK))
	rigs:kick(KICKED, KICK_PITCH, 0, KICK_DURATION)
	rigs:pose(KICKED, state, near, math.rad(LOOK))
	problem = took(kicked, math.rad(BEND) + KICK_PITCH, 0)
	if problem then
		return false, `Kicked while looking {LOOK}° up, {problem}`
	end

	rigs:destroy()

	-- 4) With no world, no hit shapes or no bend in them, the Waist takes the whole pitch and the Neck none
	local unlimited: { [string]: any } = {
		["no world"] = false,
		["no hit shapes"] = { collision = Rig.collision() },
		["no bend"] = { collision = Rig.collision(), hitShapes = {} },
	}

	for name: string, given: any in unlimited do
		local whole = Rigs.new(Rig.settings({}), Rig.drawDistance, Rig.collision(), given or nil)
		local wholeRig: any = whole:checkout(SLOT, {})
		whole:pose(SLOT, state, near, math.rad(LOOK))
		problem = took(wholeRig, math.rad(LOOK), 0)
		if problem then
			return false, `With {name}, looking {LOOK}° up, {problem}`
		end

		whole:destroy()
	end

	return true, nil
end
