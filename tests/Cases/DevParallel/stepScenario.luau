--[[
    ParallelStep's run over stand-in casts, content and clones: P9, P2, P7
    and P3 each give the main thread's line and one a clone, and the run
    fails saying the one P2 difference and the one P7 error planted
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Harness = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")
local Pool = require("../../Fixtures/DevParallel/Pool")

local SCENARIO: string = "dev/Server/Scenarios/ParallelStep.luau"
local STEP: string = "dev/Server/Parallel/Step/init.luau"
local CONTENT: string = "TestContent"
local DISTANCE: number = 4 -- Studs every cast's hit lies along it
local FARTHER: number = 4.5 -- Where clone 2's sphere casts hit instead
local HEIGHT: number = 1.5 -- The height every rest finds
local CAST_SECONDS: number = 0.002 -- Each clone's cast, as it times it
local PIECE_BYTES: number = 5000 -- So each clone's 16,128 B of P2 results come back in four pieces
local BOXES: number = 8
local BOX_SEED: number = 11
local WORKERS: number = 3

-- Where each probe's main line is printed, its clones' lines after it, P9 having none
local P2_MAIN: number = WORKERS + 1
local P7_MAIN: number = P2_MAIN + WORKERS + 1
local P3_MAIN: number = P7_MAIN + WORKERS + 1
local LINES: number = P3_MAIN + WORKERS
local DIFFERING: number = 2
local FAILING: number = 3 -- Errors in P7's desynchronized arm
local FAILURE: string = "Property Part.Size is not safe to write in parallel"
local SEPARATOR: string = "; "

-- The slot every query and box is planned beside, a 2-stud cube at the origin, and a part no slot can be
local function part(name: string, queried: boolean, x: number): any
	return {
		Name = name,
		CanCollide = true,
		CanQuery = queried,
		CFrame = roblox.CFrame.new(x, 0, 0),
		Size = roblox.Vector3.new(2, 2, 2),
		IsA = function (_: any, className: string): boolean
			return className == "BasePart"
		end,
	}
end

local SLOT: any = part("Slot", true, 0)
local LOOSE: any = part("Loose", false, 10)
local INCLUDE: { any } = { SLOT }
local SHARED: any = { step = { radius = 2, standing = 5 }, collision = { include = INCLUDE } }
local HALF_SLOT: number = 1

local PARALLEL: any = {
	step = {
		workers = WORKERS,
		slots = 1,
		boxes = BOXES,
		smallRadius = 0.5,
		slotSeed = 7,
		planSeed = 13,
		boxSeed = BOX_SEED,
		pieceBytes = PIECE_BYTES,
		answerWait = 30,
	},
}

-- Worked out from the queries' rules: 56 queries a kind for the one slot, every one a hit
local LOADED: string =
	"LoadedConfig ok, LoadedEngine ok, LoadedWorld ok, LoadedBuiltins ok, LoadedQueries ok, BuiltCasts ok, BuiltWorld ok"
local P9: string = `{LOADED}; include list the same, 1 in its own list against 1 sent`
local MAIN_HITS: string = "; hits ray 56 of 56, sweep 56 of 56, sphere 56 of 56, rest 56 of 56"
local SAME: string = "56 queries, 0 differing, 0 sign only, 0 missing, 56 hits"
local KINDS: string = `ray {SAME}; sweep {SAME}; sphere {SAME}; rest {SAME}; first difference none`
local SPHERE: string = "query 1 distance: ours 4010000000000000, theirs 4012000000000000" -- 4 against 4.5
local FAR_KINDS: string = table.concat({
	`ray {SAME}; sweep {SAME}`,
	"sphere 56 queries, 56 differing, 0 sign only, 0 missing, 56 hits",
	`rest {SAME}; first difference sphere {SPHERE}`,
}, SEPARATOR)

-- A box overlaps the slot while its nearest point sits inside a face, the first six of the boxes' gaps
local ARM: string = "8 boxes, 0 differing, 6 overlapping, 0 missing, first difference none"
local P7: { string } = {
	"ParallelStep P7 main: 8 boxes, 6 overlapping",
	`ParallelStep P7 clone 1: serial {ARM}; parallel {ARM}`,
	`ParallelStep P7 clone 2: serial {ARM}; parallel {ARM}`,
	`ParallelStep P7 clone 3: serial {ARM}; parallel failed: {FAILURE}`,
}

local SAID: string = table.concat({
	`P2 clone 2: sphere has 56 of 56 queries differing, 0 sign only, 0 missing, first {SPHERE}`,
	`P7 clone 3 parallel: failed: {FAILURE}`,
}, SEPARATOR)

--[[
    Whether a box overlaps the slot's cube, its center nearer than both
    halves on every axis
--]]

local function touches(center: vector, size: vector): boolean
	return math.abs(center.x) < HALF_SLOT + size.x / 2
		and math.abs(center.y) < HALF_SLOT + size.y / 2
		and math.abs(center.z) < HALF_SLOT + size.z / 2
end

--[[
    Casts that hit the slot at one place at that distance for a sphere and
    DISTANCE for the rest, every rest finding HEIGHT
--]]

local function collision(sphere: number): any
	local function hit(distance: number): any
		local at: vector, up: vector = vector.create(1, 2, 3), vector.create(0, 1, 0)

		return {
			instance = SLOT,
			position = at,
			normal = up,
			distance = distance,
			material = roblox.Enum.Material.Plastic,
		}
	end

	return {
		ray = function (): any
			return hit(DISTANCE)
		end,

		sweep = function (): any
			return hit(DISTANCE)
		end,

		sphere = function (): any
			return hit(sphere)
		end,

		rest = function (): number
			return HEIGHT
		end,

		overlap = touches,
	}
end

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local replicated: any = dataModel:GetService("ReplicatedStorage")
	local Builtins: any = loaded.require(server.Parallel.Builtins)
	local Queries: any = loaded.require(server.Parallel.Queries)
	local Work: any = loaded.require(server.Parallel.Work)
	local printed: { string } = {}
	local destroyed: number = 0

	-- Every load a step worker makes, each one done
	local attributes: { [string]: unknown } = {}
	for _, attribute: string in { Work.CONFIG, Work.ENGINE, Work.WORLD, Work.BUILTINS } do
		attributes[attribute] = true
	end

	for _, attribute: string in { Work.QUERIES, Work.CASTS, Work.WORLD_BUILT } do
		attributes[attribute] = true
	end

	-- A clone answers each probe as the step worker does, through casts of its own, but for the two set apart
	local pool: Pool.Pool = Pool.new(function (clone: Pool.Clone, topic: string, ...: any)
		local worker: number = clone.worker
		local own: any = collision(worker == DIFFERING and FARTHER or DISTANCE)

		if topic == Work.CHECK then
			local event: any, sent: { any } = ...
			local same: boolean = #sent == #INCLUDE and sent[1] == INCLUDE[1]
			event:Fire(worker, same, #INCLUDE, #sent, nil)
		elseif topic == Work.CAST then
			local pieces: any, done: any, slots: { any }, parts: { any }, hull: any, radii: { number }, seed: number =
				...
			local plan: buffer = Queries.plan(slots, hull, radii, seed)
			local results: buffer = Queries.cast(plan, hull, own, Queries.indexOf(parts))
			local total: number = buffer.len(results)

			for offset: number = 0, total - 1, PIECE_BYTES do
				local length: number = math.min(PIECE_BYTES, total - offset)
				local piece: buffer = buffer.create(length)
				buffer.copy(piece, 0, results, offset, length)
				pieces:Fire(worker, offset, piece)
			end

			done:Fire(worker, total, Queries.hash(plan), CAST_SECONDS, nil)
		elseif topic == Work.OVERLAP or topic == Work.OVERLAP_PARALLEL then
			local event: any, slots: { any }, hull: any, count: number, seed: number = ...
			if worker == FAILING and topic == Work.OVERLAP_PARALLEL then
				event:Fire(worker, nil, FAILURE)
				return
			end

			event:Fire(worker, Queries.overlaps(Queries.boxes(slots, hull, count, seed), own.overlap), nil)
		elseif topic == Work.BATTERY then
			local event: any = ...
			event:Fire(worker, Builtins.run(roblox.Instance.new("Part")), nil)
		end
	end, attributes)

	-- The main thread's Workspace holds the content, its two parts
	local content: any = {
		GetDescendants = function (): { any }
			return { SLOT, LOOSE }
		end,
	}

	local workspace: any = {
		FindFirstChild = function (_: any, name: string): any
			return name == CONTENT and content or nil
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
				local casts: any = collision(DISTANCE)
				casts.destroy = function ()
					destroyed += 1
				end

				return casts
			end,
		},
	}

	local globals: { [string]: any } = {
		print = function (line: string)
			table.insert(printed, line)
		end,
	}

	local files: { [any]: string } = { [server.Scenarios.ParallelStep] = SCENARIO, [server.Parallel.Step] = STEP }
	local scenario: any = Kit.loader(place, files, results, loaded.require, globals)(server.Scenarios.ParallelStep)
	local passed: boolean, said: string? = scenario()

	-- 1) It fails saying the planted P2 difference and P7 error, and nothing else
	if passed ~= false or said ~= SAID then
		return false, `The run gave {passed}, "{said}"`
	elseif #printed ~= LINES then
		return false, `The run printed {#printed} lines, not {LINES}: {table.concat(printed, " | ")}`
	end

	-- 2) P9: every clone's loads and include list
	for worker: number = 1, WORKERS do
		if printed[worker] ~= `ParallelStep P9 clone {worker}: {P9}` then
			return false, `P9's line {worker} was "{printed[worker]}"`
		end
	end

	-- 3) P2: the main thread's plan over the one slot of two parts, its hash and time each clone's line repeats
	local main: string = printed[P2_MAIN]
	local planned: string = "^ParallelStep P2 main: 1 slots of 2 parts, plan hash (%x+), cast ([%d%.]+ ms)"
	local hash: string?, cast: string? = string.match(main, planned)
	if not hash or string.sub(main, -#MAIN_HITS) ~= MAIN_HITS then
		return false, `P2's main line was "{main}"`
	end

	for worker: number = 1, WORKERS do
		local kinds: string = worker == DIFFERING and FAR_KINDS or KINDS
		local timed: string = `cast 2.000 ms against the main thread's {cast}`
		local line: string = `ParallelStep P2 clone {worker}: plan hash {hash}; {kinds}; {timed}`
		if printed[P2_MAIN + worker] ~= line then
			return false, `P2's line for clone {worker} was "{printed[P2_MAIN + worker]}", not "{line}"`
		end
	end

	-- 4) P7: the main thread's boxes and each clone's two arms
	for index: number, line: string in P7 do
		if printed[P7_MAIN + index - 1] ~= line then
			return false, `P7's line {index} was "{printed[P7_MAIN + index - 1]}", not "{line}"`
		end
	end

	-- 5) P3: the main thread's battery, then every clone's matching it
	if not string.find(printed[P3_MAIN], "^ParallelStep P3 main: ") then
		return false, `P3's main line was "{printed[P3_MAIN]}"`
	end

	for worker: number = 1, WORKERS do
		local line: string = printed[P3_MAIN + worker]
		if
			not string.find(line, `^ParallelStep P3 clone {worker}: %d+ sections, every section matches; timing loop `)
		then
			return false, `P3's line for clone {worker} was "{line}"`
		end
	end

	-- 6) Every clone was sent P7's boxes from its seed in each arm, five waits ran, and the casts were destroyed once
	for _, clone: Pool.Clone in pool.clones do
		local arms: { string } = {}
		for _, message: { any } in clone.sent do
			if message[1] == Work.OVERLAP or message[1] == Work.OVERLAP_PARALLEL then
				table.insert(arms, `{message[1]} {message[5]} from {message[6]}`)
			end
		end

		if
			table.concat(arms, SEPARATOR) ~= `Overlap {BOXES} from {BOX_SEED}; OverlapParallel {BOXES} from {BOX_SEED}`
		then
			return false, `Clone {clone.worker} was sent P7's {table.concat(arms, SEPARATOR)}`
		end
	end

	if pool.templates[1] ~= server.Parallel.StepWorker or table.concat(pool.waits, ",") ~= "30,30,30,30,30" then
		return false, `The pool cloned {pool.templates[1]} and waited {table.concat(pool.waits, ",")} s`
	elseif destroyed ~= 1 then
		return false, `The main thread's casts were destroyed {destroyed} times`
	end

	return true, nil
end
