--[[
    ParallelBounds' run over stand-in loads, queries and clones: each load's
    line, then P10's main thread counts and each clone's answers assembled
    from its messages, and every failed load and problem in what it says
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Harness = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")
local Pool = require("../../Fixtures/DevParallel/Pool")

local SCENARIO: string = "dev/Server/Scenarios/ParallelBounds.luau"
local BOUNDS: string = "dev/Server/Parallel/Bounds/init.luau"
local CONTENT: string = "TestContent"
local VALUE_BYTES: number = 8
local BOX_BYTES: number = 6 * VALUE_BYTES -- A box's center then its size
local BOX_SEED: number = 11
local MARKED: number = 201 -- The center x of the box clone 2 answers the other way
local DIFFERING: number = 2
local FAILING: number = 3 -- Fails on its second message, after answering its first
local SILENT: number = 4
local FAILURE: string = "Workspace:GetPartBoundsInBox is not safe to call in parallel"
local SEPARATOR: string = "; "

-- What the bounds query finds and whether the exact check is inside, by a box's width; P7's are the hull's 4
local TERRAIN: any = { Name = "Terrain" }
local WALL: any = { Name = "Wall" }
local FINDS: { [number]: { found: { any }, inside: boolean } } = {
	[1] = { found = {}, inside = false },
	[2] = { found = { TERRAIN }, inside = false },
	[3] = { found = {}, inside = true },
	[4] = { found = { WALL }, inside = true },
}

-- The one slot P7's boxes sit beside, the content's one part
local SLOT: any = {
	Name = "Slot",
	CanCollide = true,
	CanQuery = true,
	CFrame = roblox.CFrame.new(),
	Size = roblox.Vector3.new(2, 2, 2),
	IsA = function (_: any, className: string): boolean
		return className == "BasePart"
	end,
}

local INCLUDE: { any } = { SLOT }
local SHARED: any = { step = { radius = 2, standing = 5 }, collision = { include = INCLUDE } }
local HULL: any = roblox.Vector3.new(4, 5, 4) -- The step's radius either side of its center, its standing height tall
local TIMING: any = { seeds = { 1 }, warmup = 5, window = 20, interval = 1 }
local CAP: number = 10

-- Four clones, two P7 boxes, and pieces of three boxes, so the four boxes sent split across two messages
local PARALLEL: any = {
	step = { workers = 4, slots = 1, boxes = 2, slotSeed = 7, boxSeed = BOX_SEED, answerWait = 30, pieceBytes = 144 },
	bounds = { loads = { "S3", "Spread150" }, timing = TIMING, cap = CAP, parallelBoxes = 2 },
}

-- Each load's run: whether it passed and its line
local RUNS: { [string]: { passed: boolean, line: string } } = {
	S3 = { passed = true, line = "Bots S3: drove and cleaned up" },
	Spread150 = { passed = false, line = "Bots Spread150: 3 bots never moved" },
}

local S3_READS: string = "40 reads, 4 walkers, 1 dropped, 2 skipped, 0 failed"
local SPREAD_READS: string = "30 reads, 2 walkers, 0 dropped, 0 skipped, 1 failed"
local UNSOUND: string = "center (102.500, 1.250, -3.000), size (3.000, 2.000, 2.000)" -- S3's third box
local OTHERWISE: string = "box 6: ours 0000000000000000, theirs 3ff0000000000000" -- Spread150's second box

-- Worked out from the widths: the clones answer P7's two, S3's first two and Spread150's first two, 1 1 0 1 1 0
local PRINTED: { string } = {
	RUNS.S3.line,
	RUNS.Spread150.line,
	"ParallelBounds P7: 2 boxes, 0 settled (0.0%), 2 exact inside, 0 unsound, 0 Terrain-only",
	`ParallelBounds S3: 3 boxes, 2 settled (66.7%), 1 exact inside, 1 unsound, 1 Terrain-only; {S3_READS}`,
	`ParallelBounds Spread150: 2 boxes, 1 settled (50.0%), 0 exact inside, 0 unsound, 1 Terrain-only; {SPREAD_READS}`,
	"ParallelBounds clone 1: 6 boxes compared, 0 differing, first difference none",
	`ParallelBounds clone 2: 6 boxes compared, 1 differing, first difference {OTHERWISE}`,
	`ParallelBounds clone 3: failed: {FAILURE}`,
	"ParallelBounds clone 4: no answer within 30 s",
}

local SAID: string = table.concat({
	RUNS.Spread150.line,
	`S3: 1 of 3 boxes unsound, the first at {UNSOUND}`,
	`clone 2: 1 of 6 boxes answered otherwise than the main thread, first {OTHERWISE}`,
	`clone 3: failed: {FAILURE}`,
	"no answer from clone 4 within 30 s",
}, SEPARATOR)

-- Each message every clone was sent: P7's two rebuilt and S3's two and Spread150's first, then Spread150's second
local MESSAGES: string = "Bounds at 0: 2 rebuilt from seed 11, 3 sent; Bounds at 5: 0 rebuilt from seed 11, 1 sent"

--[[
    A load's recording of the boxes given, each its center then its size,
    with its own counts: dropped, reads, skipped and failed
--]]

local function recording(name: string, boxes: { { number } }, counts: { number }): any
	local stream: buffer = buffer.create(#boxes * BOX_BYTES)
	for index: number, box: { number } in boxes do
		for value: number, number: number in box do
			buffer.writef64(stream, (index - 1) * BOX_BYTES + (value - 1) * VALUE_BYTES, number)
		end
	end

	return {
		name = name,
		boxes = stream,
		recorded = #boxes,
		dropped = counts[1],
		reads = counts[2],
		walkers = #boxes + counts[1],
		skipped = counts[3],
		failed = counts[4],
	}
end

local RECORDINGS: { [string]: any } = {
	S3 = recording(
		"S3",
		{ { 100, 1, 0, 1, 2, 2 }, { 101, 1, 0, 2, 2, 2 }, { 102.5, 1.25, -3, 3, 2, 2 } },
		{ 1, 40, 2, 0 }
	),
	Spread150 = recording("Spread150", { { 200, 1, 0, 2, 2, 2 }, { MARKED, 1, 0, 1, 2, 2 } }, { 0, 30, 0, 1 }),
}

--[[
    A clone's messages, each its topic, its first box's place, P7's boxes
    it rebuilt and their seed, and the boxes it was sent
--]]

local function messages(clone: Pool.Clone): string
	local said: { string } = {}
	for _, message: { any } in clone.sent do
		local rebuilt: string = `{message[6]} rebuilt from seed {message[7]}`
		table.insert(said, `{message[1]} at {message[3]}: {rebuilt}, {buffer.len(message[8]) // BOX_BYTES} sent`)
	end

	return table.concat(said, SEPARATOR)
end

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local replicated: any = dataModel:GetService("ReplicatedStorage")
	local Queries: any = loaded.require(server.Parallel.Queries)
	local Work: any = loaded.require(server.Parallel.Work)
	local printed: { string } = {}
	local runs: { any } = {}
	local destroyed: number = 0

	-- A clone answers as the step worker does, its boxes through the same widths, but for the three set apart
	local pool: Pool.Pool = Pool.new(function (clone: Pool.Clone, topic: string, ...: any)
		local event: any, at: number, slots: { any }, hull: any, count: number, seed: number, sent: buffer = ...
		if topic ~= Work.BOUNDS or clone.worker == SILENT then
			return
		elseif clone.worker == FAILING and at > 0 then
			event:Fire(clone.worker, at, nil, FAILURE)
			return
		end

		local rebuilt: buffer = Queries.boxes(slots, hull, count, seed)
		local boxes: buffer = buffer.create(buffer.len(rebuilt) + buffer.len(sent))
		buffer.copy(boxes, 0, rebuilt)
		buffer.copy(boxes, buffer.len(rebuilt), sent)

		local answers: buffer = Queries.overlaps(boxes, function (center: vector, size: vector): boolean
			local found: boolean = #FINDS[size.x].found > 0
			if clone.worker == DIFFERING and center.x == MARKED then
				return not found
			end

			return found
		end)

		event:Fire(clone.worker, at, answers, nil)
	end, {})

	-- The main thread's Workspace: the content's one part, the Terrain, and a bounds query by width through P7's filter
	local content: any = {
		GetDescendants = function (): { any }
			return { SLOT }
		end,
	}

	local workspace: any = {
		Terrain = TERRAIN,

		FindFirstChild = function (_: any, name: string): any
			return name == CONTENT and content or nil
		end,

		GetPartBoundsInBox = function (_: any, _box: any, size: any, params: any): { any }
			local include: boolean = params.FilterType == roblox.Enum.RaycastFilterType.Include
			if not include or params.FilterDescendantsInstances ~= INCLUDE or params.RespectCanCollide ~= true then
				error("The bounds query was handed a filter other than the exact check's")
			end

			return FINDS[size.X].found
		end,
	}

	local place: any = {
		GetService = function (_: any, name: string): any
			return name == "Workspace" and workspace or dataModel:GetService(name)
		end,
	}

	local results: { [any]: any } = {
		[replicated.Shared.Dev.Config] = SHARED,
		[server.Config.Parallel] = PARALLEL,
		[server.Parallel.Pool] = pool,

		[replicated.Packages.Tread.Step.Engine] = {
			casts = function (_collision: any): any
				return {
					overlap = function (_center: vector, size: vector): boolean
						return FINDS[size.x].inside
					end,

					destroy = function ()
						destroyed += 1
					end,
				}
			end,
		},

		[server.Bots.Run] = {
			run = function (name: string, timing: any, probe: any, _: any, _serial: boolean?): (boolean, string)
				table.insert(runs, { name = name, timing = timing, probe = probe })

				return RUNS[name].passed, RUNS[name].line
			end,
		},

		[server.Parallel.Settles] = {
			new = function (name: string, cap: number, step: any): any
				return { name = name, cap = cap, step = step }
			end,

			probe = function (sampler: any): any
				return { sampler = sampler }
			end,

			recording = function (sampler: any): any
				return RECORDINGS[sampler.name]
			end,
		},
	}

	-- Lune has no overlap query, so OverlapParams is a plain table of the filter
	local globals: { [string]: any } = {
		OverlapParams = {
			new = function (): { [string]: any }
				return {}
			end,
		},

		print = function (line: string)
			table.insert(printed, line)
		end,
	}

	local files: { [any]: string } = { [server.Scenarios.ParallelBounds] = SCENARIO, [server.Parallel.Bounds] = BOUNDS }
	local scenario: any = Kit.loader(place, files, results, loaded.require, globals)(server.Scenarios.ParallelBounds)
	local passed: boolean, said: string? = scenario()

	-- 1) Each load ran with the bounds block's timing and a probe of its own sampler, at the block's cap
	for index: number, run: any in runs do
		local sampler: any = run.probe.sampler
		if run.timing ~= TIMING or sampler.name ~= run.name or sampler.cap ~= CAP or sampler.step ~= SHARED.step then
			return false,
				`Run {index}, {run.name}, was not handed its own sampler's probe at the block's timing and cap`
		end
	end

	-- 2) Every line printed in order: the loads', then the sources' and the clones'
	for index: number, line: string in PRINTED do
		if printed[index] ~= line then
			return false, `Line {index} was "{printed[index]}", not "{line}"`
		end
	end

	if #printed ~= #PRINTED or #runs ~= #PARALLEL.bounds.loads then
		return false, `The run printed {#printed} lines over {#runs} loads, not {#PRINTED} over 2`
	end

	-- 3) It fails, saying the failed load's line and then every problem
	if passed ~= false or said ~= SAID then
		return false, `The run gave {passed}, "{said}"`
	end

	-- 4) Every clone of the step worker was sent the same two messages, waited on once for the step block's wait
	for _, clone: Pool.Clone in pool.clones do
		local hull: any = clone.sent[1] and clone.sent[1][5]
		local slots: { any } = clone.sent[1] and clone.sent[1][4] or {}
		if messages(clone) ~= MESSAGES or hull ~= HULL or slots[1] ~= SLOT or #slots ~= 1 then
			return false, `Clone {clone.worker} was sent {messages(clone)}, with a hull of {hull}`
		end
	end

	if pool.templates[1] ~= server.Parallel.StepWorker or table.concat(pool.waits, ",") ~= "30" then
		return false, `The pool cloned {pool.templates[1]} and waited {table.concat(pool.waits, ",")} s`
	elseif destroyed ~= 1 then
		return false, `The exact check's casts were destroyed {destroyed} times`
	end

	return true, nil
end
