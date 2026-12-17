--[[
    The aim pitch's tilt of the hit shapes, live: an NPC aiming up on a floor
    of its own, its history's shapes against Roblox's own CFrames and a ray
    test, and the DevRig's Waist turned the same way against Shapes.place
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Ballistics = require(ReplicatedStorage.Shared.Dev.Ballistics)
local Command = require(Packages.Tread.Codec.Command)
local Constants = require(Packages.Tread.Constants)

local Game = require(ServerScriptService.Server.Game)
local Held = require(ServerScriptService.Server.Functions.Held)
local Testbed = require(ServerScriptService.Server.Scenarios.Staff.Testbed)
local Types = require(ServerScriptService.Server.Scenarios.Staff.Config.Types.Testbed)
local WaistTurn = require(ServerScriptService.Server.Scenarios.Staff.WaistTurn)

local CENTER: Vector3 = require(ServerScriptService.Server.Config.HitTilt).center
local PITCH: number = require(ServerScriptService.Server.Config.HitTilt).pitch
local YAW: number = require(ServerScriptService.Server.Config.HitTilt).yaw
local LEAN: number = require(ServerScriptService.Server.Config.HitTilt).lean
local ABOVE: number = require(ServerScriptService.Server.Config.HitTilt).above
local CLOSE: number = require(ServerScriptService.Server.Config.HitTilt).close
local SETTLE: number = require(ServerScriptService.Server.Config.HitTilt).waits.settle
local STEPS: number = require(ServerScriptService.Server.Config.HitTilt).waits.steps
local READS: number = require(ServerScriptService.Server.Config.HitTilt).waits.reads
local NAME: string = "HitTilt"
local POSTURE: string = "Stand"
local HEAD: string = "head" -- The dev table's head zone
local AHEAD: number = 0 -- A yaw that faces -Z, as the NPC is built facing and the DevRig stands
local DOWN: Vector3 = Vector3.new(0, -1, 0)

-- The frame a sample's feet and yaw stand in, the step's yaw turning -Z toward -X as CFrame.Angles turns about Y
local function standing(sample: Tread.Sample): CFrame
	return CFrame.new(sample.position) * CFrame.Angles(0, sample.yaw, 0)
end

-- The frame the upper body turns in, at the waist above the feet, by the lean first and the pitch second
local function tilted(sample: Tread.Sample, waist: number, lean: number, pitch: number): CFrame
	return standing(sample) * CFrame.new(0, waist, 0) * CFrame.Angles(pitch, 0, -math.rad(lean))
end

-- Where Roblox's own CFrames put an own-space point of the sample's shapes: tilted at the waist only above it
local function composed(sample: Tread.Sample, at: Vector3, waist: number, lean: number, pitch: number): Vector3
	if at.Y > waist then
		return tilted(sample, waist, lean, pitch) * Vector3.new(at.X, at.Y - waist, at.Z)
	end

	return standing(sample) * at
end

--[[
    The NPC built on the floor, landed, then aiming up, turned and leaning,
    and its sample read on a relay tick once its lean has eased in, or nil
    when a wait failed
--]]

local function aim(testbed: Types.Testbed, problems: { string }): Tread.Sample?
	local server: Tread.Server = Game.get()
	local npc: Tread.Npc = server:createNpc(testbed:place(Vector3.zero, AHEAD))
	testbed:own(function ()
		npc:destroy()
	end)

	local landed: boolean = Held(
		testbed:waitFor("the NPC to land", function (_: number): boolean
			return npc:getState().grounded
		end, SETTLE),
		problems
	)

	if not landed then
		return nil
	end

	local command: Tread.Command = Command.new()
	command.yaw = YAW
	command.pitch = PITCH
	command.lean = LEAN
	npc:command(command)

	if not Held(testbed:ticks(STEPS), problems) then
		return nil
	end

	local found: Tread.Sample? = nil
	local sampled: boolean, failure: any = testbed
		:sample(READS, function (relayTick: number): string?
			found = server:sampleAt(npc, relayTick)
			if found == nil then
				return "the NPC had no sample"
			end

			return nil
		end)
		:await()

	local sample: Tread.Sample? = found
	if not sampled then
		table.insert(problems, tostring(failure))

		return nil
	elseif failure or not sample then
		table.insert(problems, `the history: {failure}`)

		return nil
	end

	return sample
end

--[[
    The sample's shapes against Roblox's own composition at the aim held to
    the shared table's bend, the points at or below the waist untilted, the
    head back along the facing, and a ray down the tilted axis striking the
    head where one down the upright line does not
--]]

local function history(
	sample: Tread.Sample,
	shared: Tread.Shared,
	lean: number,
	problems: { string },
	figures: { string }
)
	local stand = shared.hitShapes.Stand
	local waist: number = stand.waist
	local bend: number? = shared.hitShapes.bend
	local pitch: number = bend and math.min(PITCH, math.rad(bend)) or PITCH

	if sample.posture ~= POSTURE then
		table.insert(problems, `the NPC's sample was placed {sample.posture}, not {POSTURE}`)

		return
	end

	-- 1) Every placed point beside Roblox's composition, the tilted and the untilted apart
	local worstTilted: number = 0
	local worstUntilted: number = 0
	local points: number = 0

	local function compare(name: string, got: Vector3, at: Vector3)
		local gap: number = (got - composed(sample, at, waist, lean, pitch)).Magnitude
		points += 1

		if at.Y > waist then
			worstTilted = math.max(worstTilted, gap)
		else
			worstUntilted = math.max(worstUntilted, gap)
		end

		if gap > CLOSE then
			table.insert(problems, `the {name} sat {gap} studs from Roblox's composition`)
		end
	end

	compare("body's bottom", sample.body.from, stand.body.from)
	compare("body's top", sample.body.to, stand.body.to)

	for name: string, shape: Tread.Shape in stand.zones do
		local placed: Tread.Shape? = sample.zones[name]
		if placed then
			compare(`{name}'s first end`, placed.from, shape.from)
			compare(`{name}'s second end`, placed.to, shape.to)
		else
			table.insert(problems, `the sample placed no {name}`)
		end
	end

	table.insert(
		figures,
		string.format(
			"%d points within %.5f studs of the CFrames above the waist and %.5f at or below it",
			points,
			worstTilted,
			worstUntilted
		)
	)

	-- 2) The head back along the facing from where it would stand upright
	local head: Tread.Shape? = sample.zones[HEAD]
	local given: Tread.Shape? = stand.zones[HEAD]
	if not head or not given then
		table.insert(problems, `the dev table or the sample has no {HEAD}`)

		return
	end

	local back: Vector3 = -standing(sample).LookVector
	local upright: Vector3 = standing(sample) * ((given.from + given.to) / 2)
	local behind: number = ((head.from + head.to) / 2 - upright):Dot(back)
	if not (behind > CLOSE) then
		table.insert(problems, `aiming up, the head sat {behind} studs back along the facing, not behind it`)
	end

	table.insert(figures, string.format("the head sat %.3f studs back along the facing", behind))

	-- 3) A ray down the tilted axis strikes the head; one down the upright line through its old place does not
	local reach: number = given.to.Y - waist + ABOVE
	local axis: Vector3 = tilted(sample, waist, lean, pitch).UpVector
	local pivot: Vector3 = standing(sample) * Vector3.new(0, waist, 0)
	local over: Vector3 = standing(sample) * Vector3.new(0, given.to.Y + ABOVE, 0)

	local along: string? = Ballistics.zone(pivot + axis * reach, -axis, reach, sample.body, sample.zones)
	local straight: string? = Ballistics.zone(over, DOWN, reach, sample.body, sample.zones)

	if along ~= HEAD then
		table.insert(problems, `the ray down the tilted axis struck {tostring(along)}, not the {HEAD}`)
	end

	if straight == HEAD then
		table.insert(problems, `the ray down through the upright {HEAD}'s place struck the {HEAD}`)
	end

	table.insert(
		figures,
		`a ray down the tilted axis struck {tostring(along)}, and one down the upright line {tostring(straight)}`
	)
end

--[[
    Everything once the floor stands: the lean in the history's whole steps,
    the NPC's sample judged against Roblox's own composition, then the
    DevRig's Waist turned by the same lean and held pitch
--]]

local function run(testbed: Types.Testbed, problems: { string }, figures: { string })
	local _, shared: Tread.Shared = Game.get()

	-- The lean in the history's whole steps of the limit, as the step quantizes it each tick
	local limit: number = shared.step.lean
	local lean: number = math.round(LEAN / limit * Constants.LEAN_STEPS) * limit / Constants.LEAN_STEPS

	local sample: Tread.Sample? = aim(testbed, problems)
	if sample then
		history(sample, shared, lean, problems, figures)
	end

	WaistTurn(testbed, shared, lean, problems, figures)
end

return function (): (boolean, string | nil)
	return Testbed.run(NAME, CENTER, run)
end
