--[[
    The dev game's shared table is the approved example's but for its engine
    casts, sprint settings, head slide, crouch slide, mantle reach and
    exclusions, bend, Stand waist and radius, and Downed body, all
    normalized before hashing
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Harness = require("../../Fixtures/DevShared/Harness")

local MANTLE_REACH: number = 2.5 -- Studs past the hull's front, the dev place's
local SPRINT_RAMP: number = 0.5 -- Seconds in the dev place, where the fixed course uses instant sprint
local BEND: number = 40 -- Degrees from level, where the fixture's shapes take any pitch
local STAND_WAIST: number = 2.4 -- Studs, the DevRig's Waist joint above its lowest point
local STAND_BODY: number = 1.7 -- Studs, the smallest tenth that holds every Stand zone at any pitch and lean
local DOWNED_BODY: { [string]: any } = {
	from = roblox.Vector3.new(0, 0.6, 2.1),
	to = roblox.Vector3.new(0, 0.6, -2.3),
	radius = 0.81,
}

-- Every key either table holds, sorted
local function keys(a: { [string]: any }, b: { [string]: any }): { string }
	local names: { string } = {}

	for name: string in a do
		table.insert(names, name)
	end

	for name: string in b do
		if a[name] == nil then
			table.insert(names, name)
		end
	end

	table.sort(names)

	return names
end

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local Config: any = loaded.Config
	local shared: { [string]: any } = loaded.shared
	local example: { [string]: any } = loaded.Example.shared()

	-- The one part that differs by design: an include list where the fixture passes four functions
	local collision: { [string]: any } = shared.collision
	local include: { any }? = collision.include
	if not include or #include ~= 2 or include[1] ~= loaded.content or include[2] ~= loaded.terrain then
		return false, "collision.include is not Workspace.TestContent and Workspace.Terrain"
	end

	for name: string in collision do
		if name ~= "include" then
			return false, `collision gives {name} beside its include list`
		end
	end

	-- The hash names each instance of the include list, which the fixture's functions don't give
	if Config.hash(shared) == Config.hash(example) then
		return false, "The two hashed alike with different collision tables, so the hash read neither"
	end

	local copy: { [string]: any } = table.clone(shared)
	copy.collision = example.collision

	-- The other parts that differ by design: the dev place's own head slide, where Frontier Zero has set none, its
	-- crouch slide, which Frontier Zero has none of, its longer mantle reach, its bend, which the fixture leaves out,
	-- its Stand waist and body, and its Downed body, sized to hold the zones
	local stand: { [string]: any } = shared.hitShapes.Stand
	local downed: { [string]: any } = shared.hitShapes.Downed
	local body: { [string]: any } = table.clone(stand.body)
	local exampleStep: { [string]: any } = example.step
	local exampleStand: { [string]: any } = example.hitShapes.Stand
	local exampleDowned: { [string]: any } = example.hitShapes.Downed
	local exclude: { any }? = shared.step.mantleExclude
	if shared.step.slide == nil or example.step.slide ~= nil then
		return false, "The dev table gives no crouch slide, or the approved example's gives one"
	elseif shared.step.sprintRamp ~= SPRINT_RAMP or exampleStep.sprintRamp ~= 0 then
		return false, `The dev sprint ramp is {shared.step.sprintRamp} and the fixture's is {exampleStep.sprintRamp}`
	elseif shared.step.sprintForwardOnly ~= true or exampleStep.sprintForwardOnly ~= nil then
		return false, "Only the dev table should require forward input for a sprint"
	elseif shared.step.mantleReach ~= MANTLE_REACH then
		return false, `The dev table's mantle reach is {shared.step.mantleReach} studs, not {MANTLE_REACH}`
	elseif not exclude or #exclude ~= 1 or exclude[1] ~= loaded.terrain then
		return false, "The dev table must exclude Workspace.Terrain alone from mantles"
	elseif shared.hitShapes.bend ~= BEND or example.hitShapes.bend ~= nil then
		return false, `The dev table's bend is {shared.hitShapes.bend}, not {BEND}, or the approved example gives one`
	elseif stand.waist ~= STAND_WAIST or stand.body.radius ~= STAND_BODY then
		return false, `The dev table's Stand waist is {stand.waist} and its body {stand.body.radius} studs`
	elseif Config.hash(downed.body) ~= Config.hash(DOWNED_BODY) then
		return false, `The dev Downed body spans {downed.body.from} to {downed.body.to} at {downed.body.radius} studs`
	end

	local step: { [string]: any } = table.clone(shared.step)
	step.sprintRamp = exampleStep.sprintRamp
	step.sprintForwardOnly = nil
	step.headSlide = exampleStep.headSlide
	step.mantleReach = exampleStep.mantleReach
	step.mantleExclude = nil
	step.slide = nil
	copy.step = step

	body.radius = exampleStand.body.radius

	local standCopy: { [string]: any } = table.clone(stand)
	standCopy.waist = exampleStand.waist
	standCopy.body = body

	local downedCopy: { [string]: any } = table.clone(downed)
	downedCopy.body = exampleDowned.body

	local hitShapes: { [string]: any } = table.clone(shared.hitShapes)
	hitShapes.Stand = standCopy
	hitShapes.Downed = downedCopy
	hitShapes.bend = nil
	copy.hitShapes = hitShapes

	if Config.hash(copy) == Config.hash(example) then
		return true, nil
	end

	-- Each top-level key that hashes differently, for the report
	local differ: { string } = {}
	for _, name: string in keys(copy, example) do
		if Config.hash({ [name] = copy[name] }) ~= Config.hash({ [name] = example[name] }) then
			table.insert(differ, name)
		end
	end

	return false, `The dev table differs from the approved example's in {table.concat(differ, ", ")}`
end
