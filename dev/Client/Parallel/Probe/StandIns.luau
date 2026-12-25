--[[
    P8 on the client, over stand-ins of the remote rigs drawn: the off arm,
    the serial arm with the main thread bending every leg, then each worker
    count's arm, each stamping its steps and reading a foot at each render
--]]

--!strict
local Workspace = game:GetService("Workspace")

local Cost = require(script.Parent.Parent.Parent.Cost)
local Lines = require(script.Parent.Parent.Lines)
local ParallelConfig = require(script.Parent.Parent.Parent.Config).parallel
local Rig = require(script.Parent.Parent.Parent.Rig)
local Work = require(script.Parent.Parent.Work)

local Pool = require(script.Parent.Pool)

local READY_WAIT: number = ParallelConfig.readyWait
local BEND_WORKERS: { number } = ParallelConfig.bend.workers
local BEND_STEPS: number = ParallelConfig.bend.steps
local BEND_SECONDS: number = ParallelConfig.bend.seconds
local SETTLE: number = ParallelConfig.bend.settle
local AT: Vector3 = ParallelConfig.bend.at
local RISE: Work.Rise = ParallelConfig.bend.rise
local STEPPED: string = Work.STEPPED
local HOME: string = "ParallelStandIns" -- The Workspace folder an arm's stand-ins stand in

local SIGNALS: { [string]: RBXScriptSignal<number> } = Work.signals()

-- How a P8 arm bends its stand-ins: not at all, on the main thread, or on workers
type Mode = "off" | "serial" | "workers"

local StandIns = {}

--[[
    Readies a clone of the rig template as a stand-in: no Humanoid, script,
    socket, no-collision pair or Animator, so its joints keep whatever is
    written to them, nothing that collides, is queried or is touched, and
    its root alone anchored, as Tread's pool readies its own clone
--]]

local function strip(rig: Model)
	local root: BasePart? = rig.PrimaryPart

	for _, item: Instance in rig:GetDescendants() do
		if
			item:IsA("Humanoid")
			or item:IsA("BaseScript")
			or item:IsA("BallSocketConstraint")
			or item:IsA("NoCollisionConstraint")
			or item:IsA("AnimationController")
			or item:IsA("Animator")
		then
			item:Destroy()
		elseif item:IsA("BasePart") then
			item.Anchored = item == root
			item.CanCollide = false
			item.CanQuery = false
			item.CanTouch = false
		end
	end
end

-- Fills the folder with that many stand-ins, every one where the stand-ins stand, and gives them
local function standIns(folder: Folder, count: number): { Model }
	local prepared: Model = Rig.template():Clone()
	strip(prepared)
	prepared:PivotTo(CFrame.new(AT))

	local rigs: { Model } = {}
	for _ = 1, count do
		local rig: Model = prepared:Clone()
		rig.Parent = folder
		table.insert(rigs, rig)
	end

	prepared:Destroy()

	return rigs
end

-- The rigs cut into that many slices end to end, the first ones a rig longer when they don't divide
local function slices(rigs: { Model }, count: number): { { Model } }
	local cut: { { Model } } = {}
	local from: number = 1

	for index: number = 1, count do
		local length: number = #rigs // count
		if index <= #rigs % count then
			length += 1
		end

		local slice: { Model } = {}
		table.move(rigs, from, from + length - 1, 1, slice)
		table.insert(cut, slice)
		from += length
	end

	return cut
end

-- The main thread's own callback in the serial arm, kept in a worker's sample layout, its resume its solve's end
local function record(samples: { number }, step: number, start: number, solved: number, written: number, before: number)
	local layout: typeof(Work.BENDING) = Work.BENDING
	local at: number = #samples

	samples[at + layout.STEP] = step
	samples[at + layout.START] = start
	samples[at + layout.SOLVED] = solved
	samples[at + layout.SYNCED] = solved
	samples[at + layout.WRITTEN] = written
	samples[at + layout.BEFORE] = before
	samples[at + layout.AFTER] = before
end

--[[
    One of P8's arms over stand-ins of its own: off, serial with the main
    thread solving and writing every leg in its PreSimulation handler, or
    on that many workers, a slice each. After the settle, it stamps each
    step's PreSimulation and PostSimulation and reads each slice's first
    foot at PreRender, until its steps or seconds run out. Every connection,
    worker and stand-in it made goes whatever happened
--]]

local function arm(rigCount: number, mode: Mode, workers: number, live: () -> boolean): (Lines.Arm?, string?)
	local folder: Folder = Instance.new("Folder")
	folder.Name = HOME

	local connections: { RBXScriptConnection } = {}
	local counters: SharedTable = SharedTable.new()
	counters[STEPPED] = 0

	local ran: boolean, made: any, failure: any = pcall(function (): (Lines.Arm?, string?)
		local rigs: { Model } = standIns(folder, rigCount)
		folder.Parent = Workspace

		local cut: { { Model } } = {}
		if mode == "serial" then
			cut = { rigs }
		elseif mode == "workers" then
			cut = slices(rigs, math.min(workers, rigCount))
		end

		-- Each slice's set on the main thread, whose first foot is read, and which the serial arm also bends
		local reads: { Work.Set } = {}
		for _, slice: { Model } in cut do
			table.insert(reads, Work.set(slice, Rig.joints))
		end

		local pres: { [number]: number } = {}
		local posts: { [number]: number } = {}
		local lags: { number } = {}
		local own: { number } = {}
		local recording: boolean = false
		local from: number = 0 -- The steps counted as the window began, after which a foot read shows one of its bends

		table.insert(
			connections,
			SIGNALS.PostSimulation:Connect(function ()
				local step: number = counters[STEPPED] + 1
				counters[STEPPED] = step

				if recording then
					posts[step] = os.clock()
				end
			end)
		)

		table.insert(
			connections,
			SIGNALS.PreSimulation:Connect(function ()
				local start: number = os.clock()
				local before: number = counters[STEPPED]
				local step: number = before + 1

				if recording then
					pres[step] = start
				end

				if mode ~= "serial" then
					return
				end

				local set: Work.Set = reads[1]
				Work.solve(set, Work.height(RISE, step))
				local solved: number = os.clock()

				Work.write(set)
				local written: number = os.clock()

				if recording then
					record(own, step, start, solved, written, before)
				end
			end)
		)

		if mode ~= "off" then
			table.insert(
				connections,
				SIGNALS.PreRender:Connect(function ()
					local latest: number = counters[STEPPED]
					if not recording or latest <= from then
						return
					end

					for _, set: Work.Set in reads do
						table.insert(lags, Lines.lag(Work.lifted(set), latest, RISE))
					end
				end)
			)
		end

		-- The settle, then the steps counted, then the samples, the workers' handed in at the arm's end
		local function measure(actors: { Actor }?): (Lines.Arm?, string?)
			if Pool.counted(counters, STEPPED, math.huge, SETTLE, live) == nil then
				return nil, "the window closed while the stand-ins settled"
			end

			from = counters[STEPPED]
			recording = true
			local steps: number? = Pool.counted(counters, STEPPED, BEND_STEPS, BEND_SECONDS, live)
			recording = false

			local samples: { { number } } = {}
			if mode == "serial" then
				samples = { own }
			end

			local short: string? = nil
			if actors then
				samples, short = Pool.collect(actors, live)
			end

			if steps == nil then
				return nil, "the window closed while its steps were counted"
			elseif short then
				return nil, short
			end

			-- The serial arm's one set of samples is the main thread's own, which its clause names apart
			local named: number = 0
			if mode == "workers" then
				named = #cut
			end

			return Lines.arm(named, pres, posts, samples, lags), nil
		end

		if mode ~= "workers" then
			return measure(nil)
		end

		local result: Lines.Arm? = nil
		local stopped: string? = Pool.run(#cut, live, function (actors: { Actor }): string?
			for index: number, actor: Actor in actors do
				actor:SendMessage(Work.BEND, cut[index], Rig.joints, counters, RISE)
			end

			local waited: string? = Pool.within(
				`waiting for {Lines.named(#cut)} to arm`,
				READY_WAIT,
				live,
				function (): boolean
					return Pool.marked(actors, Work.ARMED) == #actors
				end
			)

			if waited then
				return `{waited}, and {Pool.marked(actors, Work.ARMED)} of {#actors} did`
			end

			local measured: Lines.Arm?, short: string? = measure(actors)
			result = measured

			return short
		end)

		return result, stopped
	end)

	-- Everything the arm made goes, whatever it did
	for _, connection: RBXScriptConnection in connections do
		connection:Disconnect()
	end

	folder:Destroy()

	if not ran then
		return nil, `it threw: {made}`
	end

	return made, failure
end

-- P8: as many stand-ins as remote rigs are drawn, the off arm, the serial arm, then each worker count's arm
function StandIns.measure(live: () -> boolean): ({ string }, string?)
	local rigCount: number = Cost.drawn()
	if rigCount < 1 then
		return {}, "no remote rig was drawn as the window opened, so P8 had none to stand in for"
	end

	local off: Lines.Arm?, offFailure: string? = arm(rigCount, "off", 0, live)
	if not off then
		return {}, `the off arm stopped short: {offFailure}`
	end

	local arms: { Lines.Arm } = {}
	local serialArm: Lines.Arm?, serialFailure: string? = arm(rigCount, "serial", 0, live)
	if not serialArm then
		return { Lines.bend(rigCount, off, arms) }, `the serial arm stopped short: {serialFailure}`
	end

	table.insert(arms, serialArm)

	for _, workers: number in BEND_WORKERS do
		local made: Lines.Arm?, failure: string? = arm(rigCount, "workers", workers, live)
		if not made then
			return { Lines.bend(rigCount, off, arms) }, `the {Lines.named(workers)} arm stopped short: {failure}`
		end

		table.insert(arms, made)
	end

	return { Lines.bend(rigCount, off, arms) }, nil
end

return StandIns
