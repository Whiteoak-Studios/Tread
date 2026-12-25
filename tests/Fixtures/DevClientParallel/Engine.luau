--[[
    A stand-in engine for the client parallel probe's cases: a clock only it
    moves, frames firing their events in the engine's order, and workers
    running Worker.client.luau, each message taken at the next frame
--]]

--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes
local task = require("@lune/task")

local Actors = require("./Actors")
local Harness = require("../DevServer/Harness")
local Kit = require("../Exploits/Kit")

local PROBE: string = "dev/Client/Parallel/Probe/init.luau"
local WORKER: string = "dev/Client/Parallel/Worker/Worker.client.luau"
local LINES: string = "dev/Client/Parallel/Lines.luau"
local WORK: string = "dev/Client/Parallel/Work.luau"
local BEND: string = "dev/Client/Parallel/Bend.luau"

local FRAME: number = 0.016 -- Seconds each frame moves the clock on as it starts
local SIMULATE: number = 0.001 -- Seconds from the end of a frame's PreSimulation to its PostSimulation
local PASS: number = 0.0001 -- Seconds a pass of the interpreted loop takes
local SOLVE: number = 0.0002 -- Seconds a solve takes for each stand-in rig in its set
local WRITE: number = 0.0001 -- Seconds a write takes for each stand-in rig in its set
local SYNC: number = 0.00005 -- Seconds a worker's task.synchronize waits before it resumes
local PLAYER: string = "Case" -- The local player's name, which starts every line
local EVENTS: { string } = { "PreRender", "PreAnimation", "PreSimulation", "PostSimulation", "Heartbeat" }
local BEFORE_SIMULATION: { string } = { "PreRender", "PreAnimation", "PreSimulation" } -- In a frame's order

-- The probes' settings as the cases run them: two worker counts of two batches, two landing arms of two frames on
-- two workers, and P8's arms over the stand-ins with two workers, each wait a few frames long
local CONFIG: { [string]: any } = {
	attributes = { cores = "ClientCores", bend = "ClientBend" },
	readyWait = 0.5,
	resultWait = 0.25,
	cores = {
		workers = { 1, 2 },
		repeats = 2,
		workMs = 2,
		bytes = 16,
		trialPasses = 10,
		trials = 2,
		batchWait = 1,
		runWait = 5,
	},
	landing = { events = { "PreSimulation", "PostSimulation" }, workers = 2, holdMs = 0.25, frames = 2, seconds = 5 },
	bend = {
		workers = { 2 },
		steps = 2,
		seconds = 5,
		settle = FRAME / 2, -- Under a frame, so an arm settles over exactly one
		at = roblox.Vector3.zero,
		rise = { base = 0, spacing = 0.5, count = 4 },
	},
}

export type Sent = Actors.Sent

-- One line the dev scope's clientCost carried
export type Line = { label: string, measured: boolean, line: string, at: number }

export type Options = {
	drawn: number?, -- The remote rigs Cost says are drawn, 0 unless given
	silent: { [number]: { [string]: boolean } }?, -- The topics each worker index takes nothing of
}

export type Engine = {
	Probe: any,
	config: { [string]: any },
	workspace: any, -- The fake game's, which the stand-ins' folder is parented to
	lines: { Line },
	sends: { Sent },
	open: (attribute: string, label: string) -> (),
	asked: () -> string, -- Each clone's topics, clone by clone as each started
	clones: () -> number, -- The clones still standing beside the template
	connections: () -> number, -- The frame events' connections that still hold
}

type World = Actors.World

local Engine = {
	FRAME = FRAME,
	SIMULATE = SIMULATE,
	SYNC = SYNC,
}

--[[
    An instance of a class, named and parented
--]]

local function create(className: string, name: string, parent: any): any
	local instance: any = roblox.Instance.new(className)
	instance.Name = name
	instance.Parent = parent

	return instance
end

-- A stand-in for the place's rig: it clones itself, takes a pivot and holds nothing to strip
local function standInRig(): any
	return {
		Clone = function (_: any): any
			return standInRig()
		end,

		GetDescendants = function (_: any): { any }
			return {}
		end,

		PivotTo = function (_: any, _: any) end,
		Destroy = function (_: any) end,
	}
end

-- The globals the probe's modules and workers run with: the engine's clock, a SharedTable of plain tables, and a task
-- whose synchronize waits its stand-in time
local function globalsOf(world: World): { [string]: any }
	return {
		os = {
			clock = function (): number
				return world.now
			end,
		},

		SharedTable = {
			new = function (from: { [any]: any }?): { [any]: any }
				return from and table.clone(from) or {}
			end,

			size = function (shared: { [any]: any }): number
				local count: number = 0
				for _ in shared do
					count += 1
				end

				return count
			end,
		},

		task = {
			spawn = task.spawn,
			desynchronize = function () end,
			synchronize = function ()
				world.now += SYNC
			end,
		},
	}
end

-- Work as the probe and its workers require it, its rig work stood in: a set is its rigs, each solve and write moves
-- the clock by its rigs, and the first rig's foot shows the height last written to it
local function workOf(world: World, real: { [string]: any }): { [string]: any }
	local stood: { [string]: any } = table.clone(real)

	stood.busy = function (seconds: number): number
		world.now += seconds

		return 1
	end

	stood.set = function (rigs: { any }, _: any): { [string]: any }
		return { rigs = rigs }
	end

	stood.solve = function (set: { [string]: any }, height: number)
		world.now += SOLVE * #set.rigs
		set.height = height
	end

	stood.write = function (set: { [string]: any })
		world.now += WRITE * #set.rigs
		for _, rig: { [string]: any } in set.rigs do
			rig.shown = set.height
		end
	end

	stood.lifted = function (set: { [string]: any }): number
		return set.rigs[1].shown
	end

	return stood
end

--[[
    The probe in a fresh fake game, beside Lines, Work, Bend and the worker
    template as the dev client holds them, over this engine's clock and
    frames, with Config, Cost, Rig, the loop and clientCost stood in
--]]

function Engine.new(options: Options): Engine
	local loaded: Harness.Loaded = Harness.load()
	local dataModel: any = loaded.game
	local replicated: any = dataModel:GetService("ReplicatedStorage")
	local workspace: any = dataModel:GetService("Workspace")

	local world: World = Actors.world()
	local lines: { Line } = {}

	local client: any = create("Folder", "Client", replicated)
	local parallel: any = create("Folder", "Parallel", client)
	local probe: any = create("ModuleScript", "Probe", parallel)
	local work: any = create("ModuleScript", "Work", parallel)
	create("LocalScript", "Worker", create("Actor", "Worker", parallel))

	local files: { [any]: string } = {
		[probe] = PROBE,
		[work] = WORK,
		[create("ModuleScript", "Lines", parallel)] = LINES,
		[create("ModuleScript", "Bend", parallel)] = BEND,
	}

	local results: { [any]: any } = {
		[create("ModuleScript", "Config", client)] = { parallel = CONFIG },
		[create("ModuleScript", "Rig", client)] = { template = standInRig, joints = {} },

		[create("ModuleScript", "Cost", client)] = {
			drawn = function (): number
				return options.drawn or 0
			end,
		},

		[create("ModuleScript", "InterpretedLoop", client)] = function (_: buffer, passes: number)
			world.now += passes * PASS
		end,

		[replicated.Shared.Network.Client] = {
			clientCost = {
				fire = function (label: string, measured: boolean, line: string)
					table.insert(lines, { label = label, measured = measured, line = line, at = world.now })
				end,
			},
		},
	}

	local events: { [string]: Actors.Signal } = {}
	for _, name: string in EVENTS do
		events[name] = Actors.signal(world)
	end

	local place: any = {
		GetService = function (_: any, name: string): any
			if name == "RunService" then
				return events
			elseif name == "Players" then
				return { LocalPlayer = { Name = PLAYER } }
			end

			return dataModel:GetService(name)
		end,
	}

	local globals: { [string]: any } = globalsOf(world)
	local load: (target: any) -> any = Kit.loader(place, files, results, loaded.require, globals)
	local real: { [string]: any } = load(work)
	results[work] = workOf(world, real)

	-- Read once here, since a read yields and a frame runs inside the probe's own thread
	local source: string = fs.readFile(WORKER)

	local function run(actor: any)
		local scope: { [string]: any } = table.clone(globals)
		scope.game, scope.script, scope.require = place, actor.Worker, load
		luau.load(source, { debugName = WORKER, environment = scope })()
	end

	-- A Heartbeat wait runs a whole frame: the clock on, scripts started, messages taken, then the events in order
	events.Heartbeat.Wait = function (_: any): number
		world.now += FRAME
		Actors.start(world, parallel, real.WORKER, run)
		Actors.deliver(world, options.silent)

		for _, name: string in BEFORE_SIMULATION do
			Actors.fire(world, events[name])
		end

		world.now += SIMULATE
		Actors.fire(world, events.PostSimulation)
		Actors.fire(world, events.Heartbeat, FRAME)

		return FRAME
	end

	return {
		Probe = load(probe),
		config = CONFIG,
		workspace = workspace,
		lines = lines,
		sends = world.sends,

		-- Sets the window's attribute and fires its signal, as the dev server's scenario opening it does
		open = function (attribute: string, label: string)
			workspace:SetAttribute(attribute, label)
			Actors.fire(nil, workspace:GetAttributeChangedSignal(attribute))
		end,

		asked = function (): string
			return Actors.asked(world)
		end,

		clones = function (): number
			local count: number = 0
			for _, child: any in parallel:GetChildren() do
				if child:GetAttribute(real.WORKER) ~= nil then
					count += 1
				end
			end

			return count
		end,

		connections = function (): number
			return Actors.connected(events)
		end,
	}
end

return Engine
