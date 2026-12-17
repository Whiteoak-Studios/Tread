--[[
    ParallelStep's four probes, run in turn on clones of the step worker:
    P9's loads, P2's casts, P7's overlaps and P3's battery, each clone's
    answers or error kept by its index for the judge
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Shared = require(ReplicatedStorage.Shared.Dev.Config)
local State = require(ReplicatedStorage.Packages.Tread.Step.State)

local Builtins = require(ServerScriptService.Server.Parallel.Builtins)
local Figures = require(script.Parent.Figures)
local Pool = require(ServerScriptService.Server.Parallel.Pool)
local Queries = require(ServerScriptService.Server.Parallel.Queries)
local Work = require(ServerScriptService.Server.Parallel.Work)

local WORKERS: number = require(ServerScriptService.Server.Config.Parallel).step.workers
local SLOTS: number = require(ServerScriptService.Server.Config.Parallel).step.slots
local BOXES: number = require(ServerScriptService.Server.Config.Parallel).step.boxes
local SMALL_RADIUS: number = require(ServerScriptService.Server.Config.Parallel).step.smallRadius
local SLOT_SEED: number = require(ServerScriptService.Server.Config.Parallel).step.slotSeed
local PLAN_SEED: number = require(ServerScriptService.Server.Config.Parallel).step.planSeed
local BOX_SEED: number = require(ServerScriptService.Server.Config.Parallel).step.boxSeed
local ANSWER_WAIT: number = require(ServerScriptService.Server.Config.Parallel).step.answerWait
local CONTENT: string = "TestContent" -- The folder under the Workspace whose BaseParts P2 indexes its hits by
local SIDES: number = 2 -- The hull spans the step's radius either side of its center
local LOADS: { string } = Figures.LOADS

-- P7's two arms in the order they run, the serial one first
local ARMS: { { name: string, topic: string } } = {
	{ name = "serial", topic = Work.OVERLAP },
	{ name = "parallel", topic = Work.OVERLAP_PARALLEL },
}

type Collision = State.Collision
type OverlapTally = Queries.OverlapTally
type Result = Builtins.Result
type Loads = Figures.Loads
type Casts = Figures.Casts
type Overlaps = Figures.Overlaps
type Battery = Figures.Battery
type Figures = Figures.Figures

-- A piece of a clone's P2 results and where it goes
type Piece = {
	offset: number,
	piece: buffer,
}

-- A clone's closing P2 fire
type Closing = {
	total: number,
	hash: number,
	seconds: number,
	failure: string?,
}

local Probes = {}

-- Waits a Heartbeat at a time until every clone has answered or ANSWER_WAIT runs out, the judge naming any silent
local function await(answered: (worker: number) -> boolean)
	Pool.within(ANSWER_WAIT, function (): boolean
		for worker: number = 1, WORKERS do
			if not answered(worker) then
				return false
			end
		end

		return true
	end)
end

-- P9: each clone's load attributes read, then the main thread's include list sent to every one to check
local function probeLoads(actors: { Actor }): Loads
	local include: { Instance } = Shared.collision.include or {}
	local figures: Loads = { loads = {}, checks = {}, failures = {} }

	for worker: number, actor: Actor in actors do
		local read: { [string]: unknown } = {}
		for _, attribute: string in LOADS do
			read[attribute] = actor:GetAttribute(attribute)
		end

		figures.loads[worker] = read
	end

	Pool.answering(actors, function (worker: number, same: boolean, own: number, received: number, failure: string?)
		if failure then
			figures.failures[worker] = failure
		else
			figures.checks[worker] = { same = same, own = own, received = received }
		end
	end, function (events: { BindableEvent })
		for worker: number, actor: Actor in actors do
			actor:SendMessage(Work.CHECK, events[worker], include)
		end

		await(function (worker: number): boolean
			return figures.checks[worker] ~= nil or figures.failures[worker] ~= nil
		end)
	end)

	return figures
end

-- A clone's P2 results put back together from its pieces, or why they don't make up the total it closed with
local function assemble(pieces: { Piece }, total: number): buffer | string
	local whole: buffer = buffer.create(total)
	local held: number = 0

	for _, entry: Piece in pieces do
		local length: number = buffer.len(entry.piece)
		if entry.offset < 0 or entry.offset + length > total then
			return `a piece of {length} B at {entry.offset} runs past the {total} B it closed with`
		end

		buffer.copy(whole, entry.offset, entry.piece)
		held += length
	end

	if held ~= total then
		return `its pieces held {held} of the {total} B it closed with`
	end

	return whole
end

--[[
    P2: the main thread's plan cast serially through its own casts and
    timed, then the same plan's inputs sent to every clone from one serial
    stretch, and each clone's pieces put back together and compared
--]]

local function probeCasts(
	actors: { Actor },
	casts: Collision,
	parts: { BasePart },
	slots: { BasePart },
	hull: Vector3
): Casts
	local radii: { number } = { SMALL_RADIUS, Shared.step.radius }
	local plan: buffer = Queries.plan(slots, hull, radii, PLAN_SEED)
	local index: { [Instance]: number } = Queries.indexOf(parts)

	local began: number = os.clock()
	local ours: buffer = Queries.cast(plan, hull, casts, index)
	local seconds: number = os.clock() - began

	local figures: Casts = {
		slots = #slots,
		parts = #parts,
		hash = Queries.hash(plan),
		seconds = seconds,
		tallies = Queries.compare(plan, ours, ours),
		casts = {},
		failures = {},
	}

	local pieces: { [number]: { Piece } } = {}
	local received: { [number]: number } = {}
	local closings: { [number]: Closing } = {}

	-- In once it has closed with an error, or every byte it closed with has come
	local function done(worker: number): boolean
		local closing: Closing? = closings[worker]

		return closing ~= nil and (closing.failure ~= nil or received[worker] == closing.total)
	end

	Pool.answering(actors, function (worker: number, offset: number, piece: buffer)
		local held: { Piece } = pieces[worker] or {}
		pieces[worker] = held
		table.insert(held, { offset = offset, piece = piece })
		received[worker] = (received[worker] or 0) + buffer.len(piece)
	end, function (pieceEvents: { BindableEvent })
		Pool.answering(actors, function (worker: number, total: number, hash: number, cast: number, failure: string?)
			closings[worker] = { total = total, hash = hash, seconds = cast, failure = failure }
		end, function (closingEvents: { BindableEvent })
			-- Each clone is sent its message in this one serial stretch, so all of them cast in one parallel phase
			for worker: number, actor: Actor in actors do
				actor:SendMessage(
					Work.CAST,
					pieceEvents[worker],
					closingEvents[worker],
					slots,
					parts,
					hull,
					radii,
					PLAN_SEED
				)
			end

			await(done)
		end)
	end)

	for worker: number, closing: Closing in closings do
		local failure: string? = closing.failure
		if failure then
			figures.failures[worker] = failure
			continue
		end

		local theirs: buffer | string = assemble(pieces[worker] or {}, closing.total)
		if type(theirs) == "string" then
			figures.failures[worker] = theirs
			continue
		end

		figures.casts[worker] =
			{ hash = closing.hash, seconds = closing.seconds, tallies = Queries.compare(plan, ours, theirs) }
	end

	return figures
end

--[[
    P7: the boxes answered through the main thread's own casts, then on
    every clone in its serial arm and in its desynchronized one, each
    clone's answers compared with the main thread's
--]]

local function probeOverlaps(actors: { Actor }, casts: Collision, slots: { BasePart }, hull: Vector3): Overlaps
	local boxes: buffer = Queries.boxes(slots, hull, BOXES, BOX_SEED)
	local ours: buffer = Queries.overlaps(boxes, casts.overlap)
	local own: OverlapTally = Queries.compareOverlaps(ours, ours)
	local figures: Overlaps = { boxes = own.boxes, overlapping = own.overlapping, arms = {} }

	for _, arm: { name: string, topic: string } in ARMS do
		local answers: { [number]: buffer } = {}
		local failures: { [number]: string } = {}

		Pool.answering(actors, function (worker: number, answered: buffer?, failure: string?)
			if failure then
				failures[worker] = failure
			elseif answered then
				answers[worker] = answered
			end
		end, function (events: { BindableEvent })
			for worker: number, actor: Actor in actors do
				actor:SendMessage(arm.topic, events[worker], slots, hull, BOXES, BOX_SEED)
			end

			await(function (worker: number): boolean
				return answers[worker] ~= nil or failures[worker] ~= nil
			end)
		end)

		local tallies: { [number]: OverlapTally } = {}
		for worker: number, answered: buffer in answers do
			tallies[worker] = Queries.compareOverlaps(ours, answered)
		end

		table.insert(figures.arms, { name = arm.name, tallies = tallies, failures = failures })
	end

	return figures
end

-- P3: the battery run on an anchored part of the main thread's own, unparented, then on every clone's
local function probeBattery(actors: { Actor }): Battery
	local part: Part = Instance.new("Part")
	part.Anchored = true

	local figures: Battery = { main = Builtins.run(part), results = {}, failures = {} }
	part:Destroy()

	Pool.answering(actors, function (worker: number, result: Result?, failure: string?)
		if failure then
			figures.failures[worker] = failure
		elseif result then
			figures.results[worker] = result
		end
	end, function (events: { BindableEvent })
		for worker: number, actor: Actor in actors do
			actor:SendMessage(Work.BATTERY, events[worker])
		end

		await(function (worker: number): boolean
			return figures.results[worker] ~= nil or figures.failures[worker] ~= nil
		end)
	end)

	return figures
end

--[[
    Every probe in turn on the clones, through the main thread's own casts,
    each one's figures kept as it finishes
--]]

function Probes.run(actors: { Actor }, casts: Collision, figures: Figures)
	figures.loads = probeLoads(actors)

	local content: Instance? = Workspace:FindFirstChild(CONTENT)
	if not content then
		error(`Workspace.{CONTENT} is missing, so P2 has no parts to plan its queries beside`, 0)
	end

	local parts: { BasePart } = {}
	for _, descendant: Instance in content:GetDescendants() do
		if descendant:IsA("BasePart") then
			table.insert(parts, descendant :: BasePart)
		end
	end

	local slots: { BasePart } = Queries.slots(parts, SLOTS, SLOT_SEED)
	local hull: Vector3 = Vector3.new(SIDES * Shared.step.radius, Shared.step.standing, SIDES * Shared.step.radius)

	figures.casts = probeCasts(actors, casts, parts, slots, hull)
	figures.overlaps = probeOverlaps(actors, casts, slots, hull)
	figures.battery = probeBattery(actors)
end

return Probes
