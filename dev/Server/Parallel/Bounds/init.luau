--[[
    Probe P10 on clones of the step worker: the bounds query beside the
    exact check on P7's boxes and the loads' recorded ones, each clone's
    bounds answers compared with the main thread's, and the judge
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Engine = require(ReplicatedStorage.Packages.Tread.Step.Engine)
local Merge = require(ReplicatedStorage.Packages.Tread.Functions.Merge)
local Shared = require(ReplicatedStorage.Shared.Dev.Config)
local State = require(ReplicatedStorage.Packages.Tread.Step.State)

local Clones = require(script.Clones)
local Layout = require(ServerScriptService.Server.Parallel.Queries.Layout)
local Pieces = require(script.Pieces)
local Pool = require(ServerScriptService.Server.Parallel.Pool)
local Queries = require(ServerScriptService.Server.Parallel.Queries)
local Types = require(script.Parent.Config.Types.Bounds)

-- The Actor every step worker is cloned from, which never works itself
local Template = ServerScriptService.Server.Parallel.StepWorker

local WORKERS: number = require(ServerScriptService.Server.Config.Parallel).step.workers
local SLOTS: number = require(ServerScriptService.Server.Config.Parallel).step.slots
local BOXES: number = require(ServerScriptService.Server.Config.Parallel).step.boxes
local SLOT_SEED: number = require(ServerScriptService.Server.Config.Parallel).step.slotSeed
local BOX_SEED: number = require(ServerScriptService.Server.Config.Parallel).step.boxSeed
local ANSWER_WAIT: number = require(ServerScriptService.Server.Config.Parallel).step.answerWait
local CONTENT: string = "TestContent" -- The folder under the Workspace whose BaseParts P7's boxes sit beside
local SIDES: number = 2 -- The hull spans the step's radius either side of its center
local BOX_BYTES: number = Layout.BOX_WIDTH * Layout.VALUE_BYTES
local ANSWER_BYTES: number = Layout.OVERLAP_WIDTH * Layout.VALUE_BYTES
local P7: string = "P7" -- The name of the source P7's boxes make
local PREFIX: string = "ParallelBounds" -- What each of the probe's lines begins with
local PERCENT: number = 100
local SHARE: string = "%.1f%%"
local POINT: string = "(%.3f, %.3f, %.3f)"
local NONE: string = "none" -- A clone's first difference when there is none
local LIST_SEPARATOR: string = ", "

export type Recording = Types.Recording
export type Source = Types.Source
export type Figures = Types.Figures

type Collision = State.Collision
type OverlapTally = Queries.OverlapTally

local Bounds = {}

--[[
    One box's two answers counted into its source, from whether the exact
    check found something inside and the parts the bounds query found,
    Terrain told apart. Gives whether the bounds query found anything,
    which is the box's answer as a clone gives it
--]]

local function count(
	source: Source,
	center: vector,
	size: vector,
	inside: boolean,
	found: { BasePart },
	terrain: BasePart
): boolean
	source.boxes += 1
	if inside then
		source.inside += 1
	end

	if #found == 0 then
		source.settled += 1

		if inside then
			source.unsound += 1

			if not source.first then
				local spans: string = string.format(POINT, size.x, size.y, size.z)
				source.first = `center {string.format(POINT, center.x, center.y, center.z)}, size {spans}`
			end
		end

		return false
	end

	for _, part: BasePart in found do
		if part ~= terrain then
			return true
		end
	end

	source.terrain += 1

	return true
end

Bounds.count = count

-- A source's line: its counts and settled share, then a load's own counts
local function sourceLine(source: Source): string
	local share: number = source.boxes > 0 and PERCENT * source.settled / source.boxes or 0
	local settled: string = `{source.settled} settled ({string.format(SHARE, share)})`
	local rest: string = `{source.inside} exact inside, {source.unsound} unsound, {source.terrain} Terrain-only`
	local counts: string = `{PREFIX} {source.name}: {source.boxes} boxes, {settled}, {rest}`

	local recording: Recording? = source.recording
	if not recording then
		return counts
	end

	local reads: string = `{recording.reads} reads, {recording.walkers} walkers, {recording.dropped} dropped`

	return `{counts}; {reads}, {recording.skipped} skipped, {recording.failed} failed`
end

--[[
    The figures turned into a line a source and a line a clone, and every
    problem found: an unsound box or no boxes in a source, and a clone
    whose answers differ box by box from the main thread's, that failed or
    that stayed silent. The settled share is printed and never judged
--]]

local function judge(figures: Figures): ({ string }, { string })
	local lines: { string } = {}
	local problems: { string } = {}

	local stopped: string? = figures.stopped
	if stopped then
		table.insert(problems, `stopped short: {stopped}`)
	end

	for _, source: Source in figures.sources do
		table.insert(lines, sourceLine(source))

		if source.boxes == 0 then
			table.insert(problems, `{source.name}: no boxes`)
		end

		if source.unsound > 0 then
			local share: string = `{source.unsound} of {source.boxes} boxes`
			table.insert(problems, `{source.name}: {share} unsound, the first at {source.first}`)
		end
	end

	local expected: buffer? = figures.expected
	local silent: { string } = {}

	for worker: number = 1, figures.workers do
		local answers: buffer? = figures.answers[worker]
		local failure: string? = figures.failures[worker]

		if expected and answers then
			local tally: OverlapTally = Queries.compareOverlaps(expected, answers)
			local first: string = tally.first or NONE
			local counts: string = `{tally.boxes} boxes compared, {tally.differing} differing`
			table.insert(lines, `{PREFIX} clone {worker}: {counts}, first difference {first}`)

			if tally.differing > 0 then
				local share: string = `{tally.differing} of {tally.boxes} boxes`
				table.insert(problems, `clone {worker}: {share} answered otherwise than the main thread, first {first}`)
			end
		elseif failure then
			table.insert(lines, `{PREFIX} clone {worker}: failed: {failure}`)
			table.insert(problems, `clone {worker}: failed: {failure}`)
		else
			table.insert(lines, `{PREFIX} clone {worker}: no answer within {figures.wait} s`)
			table.insert(silent, `{worker}`)
		end
	end

	if #silent > 0 then
		local noun: string = #silent == 1 and "clone" or "clones"
		table.insert(problems, `no answer from {noun} {table.concat(silent, LIST_SEPARATOR)} within {figures.wait} s`)
	end

	return lines, problems
end

Bounds.judge = judge

-- The bounds query's filter, made as the exact check's is: the include list's parts with CanCollide on, or every part
local function filter(include: { Instance }?): OverlapParams
	local params: OverlapParams = OverlapParams.new()
	params.RespectCanCollide = true

	if include then
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = include
	else
		params.FilterType = Enum.RaycastFilterType.Exclude
	end

	return params
end

--[[
    Every box of a source through the exact check and the bounds query on
    the main thread, each counted into the source, giving the bounds
    query's answers, 1 for a box it found anything in
--]]

local function answer(source: Source, boxes: buffer, casts: Collision, params: OverlapParams): buffer
	return Queries.overlaps(boxes, function (center: vector, size: vector): boolean
		local inside: boolean = casts.overlap(center, size)
		local box: CFrame = CFrame.new(center.x, center.y, center.z)
		local found: { BasePart } = Workspace:GetPartBoundsInBox(box, Vector3.new(size.x, size.y, size.z), params)

		return count(source, center, size, inside, found, Workspace.Terrain)
	end)
end

-- A source with no box counted yet, keeping the load's own counts when it recorded the boxes
local function newSource(name: string, recording: Recording?): Source
	return { name = name, boxes = 0, settled = 0, inside = 0, unsound = 0, terrain = 0, recording = recording }
end

-- The first that many records of that many bytes from each stream, joined in order
local function joined(streams: { buffer }, counts: { number }, width: number): buffer
	local total: number = 0
	for _, records: number in counts do
		total += records
	end

	local whole: buffer = buffer.create(total * width)
	local at: number = 0
	for index: number, stream: buffer in streams do
		local length: number = counts[index] * width
		buffer.copy(whole, at, stream, 0, length)
		at += length
	end

	return whole
end

--[[
    P7's boxes and each recording's through the main thread's two queries,
    each source kept as it finishes, then the first boxes of each recording
    behind P7's through every clone's bounds query
--]]

local function probe(
	actors: { Actor },
	casts: Collision,
	recordings: { Recording },
	parallelBoxes: number,
	figures: Figures
)
	local content: Instance? = Workspace:FindFirstChild(CONTENT)
	if not content then
		error(`Workspace.{CONTENT} is missing, so P7's boxes have no parts to sit beside`, 0)
	end

	local parts: { BasePart } = {}
	for _, descendant: Instance in content:GetDescendants() do
		if descendant:IsA("BasePart") then
			table.insert(parts, descendant :: BasePart)
		end
	end

	local slots: { BasePart } = Queries.slots(parts, SLOTS, SLOT_SEED)
	local hull: Vector3 = Vector3.new(SIDES * Shared.step.radius, Shared.step.standing, SIDES * Shared.step.radius)
	local params: OverlapParams = filter(Shared.collision.include)

	local p7: Source = newSource(P7, nil)
	local answered: { buffer } = { answer(p7, Queries.boxes(slots, hull, BOXES, BOX_SEED), casts, params) }
	local answeredCounts: { number } = { p7.boxes }
	table.insert(figures.sources, p7)

	local recorded: { buffer } = {}
	local recordedCounts: { number } = {}

	for _, recording: Recording in recordings do
		local bytes: number = buffer.len(recording.boxes)
		if bytes ~= recording.recorded * BOX_BYTES then
			local said: string = `{recording.recorded} boxes of {BOX_BYTES} B it recorded`
			error(`{recording.name}'s boxes are {bytes} B, not the {said}`, 0)
		end

		local source: Source = newSource(recording.name, recording)
		local answers: buffer = answer(source, recording.boxes, casts, params)
		local first: number = math.min(parallelBoxes, recording.recorded)
		table.insert(figures.sources, source)

		table.insert(answered, answers)
		table.insert(answeredCounts, first)
		table.insert(recorded, recording.boxes)
		table.insert(recordedCounts, first)
	end

	figures.expected = joined(answered, answeredCounts, ANSWER_BYTES)
	Clones.check(actors, slots, hull, joined(recorded, recordedCounts, BOX_BYTES), figures)
end

--[[
    Runs P10 on WORKERS clones of the step worker with the loads' recorded
    boxes, each clone sent the first parallelBoxes of each, the exact
    check's casts built from the dev shared table and destroyed after,
    then judges it. The pool takes the clones away whatever happened
--]]

function Bounds.run(recordings: { Recording }, parallelBoxes: number): ({ string }, { string })
	if parallelBoxes ~= parallelBoxes // 1 or parallelBoxes < 0 then
		error(`parallelBoxes must be a whole number from 0, and got {parallelBoxes}`)
	end

	local figures: Figures = { workers = WORKERS, wait = ANSWER_WAIT, sources = {}, answers = {}, failures = {} }

	figures.stopped = Pool.with(WORKERS, function (actors: { Actor }): string?
		local casts: Collision = Engine.casts(Shared.collision)
		local ran: boolean, thrown: unknown = pcall(probe, actors, casts, recordings, parallelBoxes, figures)
		casts.destroy()

		if not ran then
			error(thrown, 0)
		end

		return nil
	end, Template)

	return judge(figures)
end

-- Every function a part lists is defined with its signature, and every function a file defines is listed
local _: Types.Own, _: Types.Pieces = Bounds, Pieces
local _: typeof(Bounds), _: typeof(Pieces) = Bounds :: Types.Own, Pieces :: Types.Pieces

-- Each sibling's functions join the module's table, and a name defined twice stops the load
Merge(Bounds, { Pieces }, "Bounds")

return Bounds :: Types.Bounds
