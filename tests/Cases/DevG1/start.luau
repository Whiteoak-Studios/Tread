--[[
    A start draw over no ground is refused and the next over ground gives a
    body settled on it from its spawn's blocks, while a start still in the air
    after its idle steps and ground under the sea line are refused
--]]

--!strict
local Environment = require("../../Environment")
local Harness = require("../../Fixtures/DevG1/Harness")

local SKIN: number = Environment.load("src/Constants.luau").SKIN -- A resting body's gap to its ground
local TOLERANCE: number = SKIN / 4 -- How far its feet may settle from a skin over the ground
local AFTER: number = 0.9 -- Past the script, which no draw here reaches
local SHOT_START: number = 15 -- The dev shared table's sinceShot start, which no step under its lock changes

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local G1: any = loaded.G1
	local low: vector = vector.create(-50, -5, -50)
	local high: vector = vector.create(50, 5, 50)

	-- 1) A floor over the box's -X half: x 25 finds no ground, then x -25 lands on it within the idle steps allowed
	local half: Harness.Part = Harness.part(vector.create(-25, -1, 0), vector.create(50, 2, 100))
	local draws: () -> number = Harness.scripted({ 0.75, 0.5, 0.25, 0.5 }, AFTER)
	local walk: Harness.Walk = Harness.context(loaded, { half }, {}, low, high, draws)
	local world: any = Harness.world(loaded, walk.context)

	local missed: any, why: string? = G1.start(world, G1.command(), walk.context)
	if missed ~= nil or why ~= "noGround" then
		return false, `A start over no ground gave {missed} and {why}, not no body and noGround`
	end

	local command: any = G1.command()
	local state: any, refused: string? = G1.start(world, command, walk.context)
	if not state then
		return false, `A start over the floor was refused: {refused}`
	end

	local feet: number = state.position.y
	local steps: number = command.number - 1
	if not state.grounded or math.abs(feet - SKIN) > TOLERANCE then
		return false, `A start over the floor ended grounded {state.grounded} with its feet at {feet}, not on it`
	elseif steps > walk.context.config.settle then
		return false, `A start took {steps} idle steps, past the {walk.context.config.settle} allowed`
	elseif state.block.sinceShot ~= SHOT_START or state.fields.beingRevived ~= false then
		return false,
			`A start's blocks hold sinceShot {state.block.sinceShot} and beingRevived {state.fields.beingRevived}`
	end

	-- 2) A run of one walk over the same counts both draws, the miss among them
	local again: Harness.Walk = Harness.context(
		loaded,
		{ half },
		{ walks = 1 },
		low,
		high,
		Harness.scripted({ 0.75, 0.5, 0.25, 0.5 }, AFTER)
	)
	local figures: any = G1.figures()
	G1.run(again.context, figures)

	if figures.started ~= 1 or figures.draws ~= 2 or figures.noGround ~= 1 then
		return false, `One walk started {figures.started} from {figures.draws} draws, {figures.noGround} with no ground`
	end

	-- 3) One idle step leaves a start half a stud up still falling
	local hasty: Harness.Walk = Harness.context(
		loaded,
		{ half },
		{ settle = 1 },
		low,
		high,
		Harness.scripted({ 0.25, 0.5 }, AFTER)
	)
	local falling: any, unsettled: string? = G1.start(Harness.world(loaded, hasty.context), G1.command(), hasty.context)

	if falling ~= nil or unsettled ~= "unsettled" then
		return false, `A start still falling after one idle step gave {falling} and {unsettled}, not unsettled`
	end

	-- 4) Ground at -5 under the sea line at 0
	local seabed: Harness.Part = Harness.part(vector.create(0, -6, 0), vector.create(100, 2, 100))
	local deep: Harness.Walk = Harness.context(
		loaded,
		{ seabed },
		{ sea = 0 },
		vector.create(-50, -10, -50),
		high,
		Harness.scripted({ 0.5, 0.5 }, AFTER)
	)
	local drowned: any, sea: string? = G1.start(Harness.world(loaded, deep.context), G1.command(), deep.context)

	if drowned ~= nil or sea ~= "sea" then
		return false, `A start on ground under the sea line gave {drowned} and {sea}, not sea`
	end

	return true, nil
end
