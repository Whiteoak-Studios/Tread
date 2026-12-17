--[[
    A run times only its walks' steps, after each start has settled: a sprint
    ends where the quantum puts it, a step counts by where it began, a walk
    past the wire's bounds ends there, and a seed gives the same walks again
--]]

--!strict
local Harness = require("../../Fixtures/DevG1/Harness")

local QUANTUM: number = 1 / 512 -- Studs a position rounds to after each step
local SPRINT_END: number = 1020 -- Quanta along Z a sprint at yaw 0 from z 20 ends at, after 20 steps of 461 each
local STEPS: number = 20 -- The run's steps a walk
local STRAIGHT: number = 0.9 -- A draw past every chance, so a step turns, toggles, jumps and idles never
local LOW: vector = vector.create(-50, -5, -50) -- The floor's own box, every start inside it
local HIGH: vector = vector.create(50, 5, 50)

-- One walk's run over parts on a box from scripted draws
local function run(
	loaded: Harness.Loaded,
	parts: { Harness.Part },
	low: vector,
	high: vector,
	list: { number }
): (any, Harness.Walk)
	local walk: Harness.Walk =
		Harness.context(loaded, parts, { walks = 1 }, low, high, Harness.scripted(list, STRAIGHT))
	local figures: any = loaded.G1.figures()
	loaded.G1.run(walk.context, figures)

	return figures, walk
end

-- A seeded run of many walks and every center the overlap query was asked of, joined
local function seeded(loaded: Harness.Loaded, parts: { Harness.Part }, seed: number): (any, string)
	local generator: any = loaded.Seeded.new(seed)
	local walk: Harness.Walk = Harness.context(
		loaded,
		parts,
		{ walks = 40 },
		vector.create(-40, -5, -40),
		vector.create(40, 5, 40),
		function (): number
			return generator:next()
		end
	)

	local figures: any = loaded.G1.figures()
	loaded.G1.run(walk.context, figures)

	local trace: { string } = {}
	for _, center: vector in walk.centers do
		table.insert(trace, `{center.x},{center.y},{center.z}`)
	end

	return figures, table.concat(trace, ";")
end

-- The counts two seeded runs must share, joined
local function counts(figures: any): string
	local steps: any = figures.stepEnds
	local timed: string = `{figures.draws} {#figures.samples} {#figures.ground} {figures.grounded} {figures.outside}`

	return `{timed} {steps.checked} {steps.overlaps} {steps.sunk} {figures.reports}`
end

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local floor: Harness.Part = Harness.part(vector.create(0, -1, 0), vector.create(100, 2, 100))

	-- 1) A sprint at yaw 0 from x 0, z 20: every step timed, on the ground, inside nothing and ending where it should
	local sprint: any, sprinted: Harness.Walk = run(loaded, { floor }, LOW, HIGH, { 0.5, 0.7, 0, 0 })
	local steps: any = sprint.stepEnds
	local finish: vector = sprinted.centers[#sprinted.centers]

	if #sprint.samples ~= STEPS or #sprint.ground ~= STEPS or sprint.grounded ~= STEPS or sprint.outside ~= 0 then
		local timed: string = `{#sprint.samples} steps, {#sprint.ground} on the ground throughout`
		return false, `The sprint timed {timed}, {sprint.grounded} ending on it and {sprint.outside} left out`
	elseif steps.checked ~= STEPS or steps.overlaps ~= 0 or steps.sunk ~= 0 or sprint.reports ~= 0 then
		local inside: string = `{steps.overlaps} overlapping, {steps.sunk} sunk and {sprint.reports} stuck`
		return false, `The sprint checked {steps.checked} step ends, {inside}`
	elseif finish.x ~= 0 or finish.z ~= SPRINT_END * QUANTUM then
		return false, `The sprint ended at x {finish.x}, z {finish.z}, not x 0, z {SPRINT_END * QUANTUM}`
	end

	-- 2) A sprint along +Z from z 9 in a box to z 10 counts its first two steps, which began in it, and leaves out 18
	local edge: any = run(
		loaded,
		{ floor },
		vector.create(-10, -5, -10),
		vector.create(10, 5, 10),
		{ 0.5, 0.95, 0.5, 0 }
	)
	if #edge.samples ~= 2 or edge.outside ~= STEPS - 2 then
		return false,
			`The sprint out of the box counted {#edge.samples} steps and left out {edge.outside}, not 2 and 18`
	end

	-- 3) A sprint along +X from x 8,191.5 passes the 8,192-stud bound in one step and ends there
	local far: Harness.Part = Harness.part(vector.create(8190, -1, 0), vector.create(100, 2, 100))
	local bound: any = run(
		loaded,
		{ far },
		vector.create(8171.5, -5, -10),
		vector.create(8211.5, 5, 10),
		{ 0.5, 0.5, 0.75, 0 }
	)

	if #bound.samples ~= 1 or bound.early ~= 1 or bound.stepEnds.checked ~= 1 or bound.walkEnds.checked ~= 1 then
		local ended: string = `{bound.early} ended early, {bound.stepEnds.checked} step ends checked`
		return false, `The sprint past the bound counted {#bound.samples} steps, {ended}`
	end

	-- 4) Over a floor with a step and a wall, seed 7 walks the same twice and seed 8 walks otherwise
	local block: Harness.Part = Harness.part(vector.create(10, 0.25, 10), vector.create(6, 0.5, 8))
	local wall: Harness.Part = Harness.part(vector.create(-15, 4, 0), vector.create(1, 8, 30))
	local parts: { Harness.Part } = { floor, block, wall }
	local first: any, firstTrace: string = seeded(loaded, parts, 7)
	local second: any, secondTrace: string = seeded(loaded, parts, 7)
	local _: any, otherTrace: string = seeded(loaded, parts, 8)

	if firstTrace ~= secondTrace or counts(first) ~= counts(second) then
		return false, `Seed 7 walked otherwise the second time: counts {counts(first)} then {counts(second)}`
	elseif otherTrace == firstTrace then
		return false, "Seed 8 walked exactly as seed 7 did"
	end

	return true, nil
end
