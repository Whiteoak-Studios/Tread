--[[
    The reveal timing's client loaded in a fresh fake game, driven on the
    case's own clocks through stand-ins for all it meets, and the check of a
    report it fires against the fields a case wants
--]]

--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes
local task = require("@lune/task")

local DevServer = require("../DevServer/Harness")

local TIMING: string = "dev/Client/RevealTiming.luau"
local CONFIG: string = "dev/Client/Config.luau"
local DATATYPE: string = "^%u" -- A name Lune's library holds a Roblox datatype, Enum or Instance under
local ATTRIBUTE: string = "RevealTiming" -- The Workspace attribute the server's probe sets, which both configs name
local START: number = 1000 -- os.clock as the module loads, seconds
local SERVER_START: number = 1.79e9 -- The server's clock as the client reads it then
local CLOSE: number = 1e-9 -- Seconds, past a float's rounding of a difference of two clock readings
local RENDER: number = 1999.4 -- Relay ticks, the render time every frame reads

-- The event's fields in the order its fire takes them
local FIELDS: { string } = { "window", "kind", "slot", "sent", "arrived", "drawn", "waited", "render", "x", "z" }

type Callback = (...any) -> ()

export type Report = { [string]: any }
export type Step = { name: string, priority: number, run: () -> () }

-- A rig as the handle hands one: its root, and whether it stands in the Workspace
export type StandIn = {
	PrimaryPart: { Position: any },
	inside: boolean,
	IsDescendantOf: (self: StandIn, ancestor: any) -> boolean,
}

-- What a case drives the module through and reads back
export type Rig = {
	config: { [string]: any }, -- The timing block of the dev client's config
	player: any, -- The local player
	steps: { Step }, -- Each render step bound
	listening: { [string]: number }, -- Listeners connected at the start, the window attribute's and any other's
	reads: { pose: number, server: number, render: number }, -- Calls into the stand-ins a frame may make
	reports: { Report }, -- Every report fired, oldest first
	poses: { [number]: boolean }, -- Whether Interpolate.pose shows each slot
	start: () -> (),
	at: (now: number) -> (), -- Sets os.clock, and the server's clock as far past SERVER_START as it is past START
	frame: (now: number) -> (), -- Sets them, then runs every render step bound
	set: (window: number?) -> (), -- The window attribute, its change told
	reveal: (slot: number, kind: string, player: any?) -> (),
	spawn: (slot: number, rig: StandIn, player: any?, kind: string?) -> (),
	despawn: (slot: number) -> (),
	model: (x: number, z: number, inside: boolean) -> StandIn, -- A rig with its root at x and z
}

local TimingRig = {}

TimingRig.ATTRIBUTE = ATTRIBUTE
TimingRig.START = START
TimingRig.RENDER = RENDER

--[[
    The server's clock as the client reads it at an os.clock reading
--]]

local function server(now: number): number
	return SERVER_START + (now - START)
end

TimingRig.server = server

--[[
    Loads the module in a fresh fake game over the dev game's mount, with
    stand-ins for all it meets but its config and Tread's state: the
    Workspace and both clocks, the render steps, the local player, Tread's
    handle and interpolation, and the dev network's event
--]]

function TimingRig.load(): Rig
	local loaded: DevServer.Loaded = DevServer.load()
	local dataModel: any = loaded.game
	local replicated: any = dataModel:GetService("ReplicatedStorage")
	local tread: any = replicated.Packages.Tread

	local clock: { now: number, server: number } = { now = START, server = SERVER_START }
	local attributes: { [string]: any } = {}
	local reveals: { Callback } = {}
	local spawned: { Callback } = {}
	local despawned: { Callback } = {}
	local changes: { [string]: { Callback } } = {}
	local slots: { [number]: { [string]: any } } = {}
	local rig: Rig

	local workspace: any = {
		GetServerTimeNow = function (_: any): number
			rig.reads.server += 1
			return clock.server
		end,

		GetAttribute = function (_: any, name: string): any
			return attributes[name]
		end,

		GetAttributeChangedSignal = function (_: any, name: string): any
			return {
				Connect = function (_: any, callback: Callback)
					local list: { Callback } = changes[name] or {}
					changes[name] = list
					table.insert(list, callback)
				end,
			}
		end,
	}

	local runService: any = {
		BindToRenderStep = function (_: any, name: string, priority: number, run: () -> ())
			table.insert(rig.steps, { name = name, priority = priority, run = run })
		end,
	}

	local player: any = roblox.Instance.new("Player")
	player.Name = "Viewer"

	local handle: any = {
		onSpawned = function (_: any, callback: Callback): () -> ()
			table.insert(spawned, callback)
			return function () end
		end,

		onDespawned = function (_: any, callback: Callback): () -> ()
			table.insert(despawned, callback)
			return function () end
		end,

		getRenderTime = function (_: any): number
			rig.reads.render += 1
			return RENDER
		end,
	}

	local interpolate: any = {
		onReveal = function (callback: Callback): () -> ()
			table.insert(reveals, callback)
			return function () end
		end,

		pose = function (slot: number, _: any): (boolean, number, number, number)
			rig.reads.pose += 1
			return rig.poses[slot] == true, 0, 0, 0
		end,
	}

	local network: any = {
		revealDrawn = {
			fire = function (...: any)
				local values: { n: number, [number]: any } = table.pack(...)
				local fired: Report = { count = values.n }
				for position: number, field: string in FIELDS do
					fired[field] = values[position]
				end

				table.insert(rig.reports, fired)
			end,
		},
	}

	local services: { [string]: any } = {
		RunService = runService,
		Workspace = workspace,
		Players = { LocalPlayer = player },
	}

	local moduleGame: any = {
		GetService = function (_: any, name: string): any
			return services[name] or dataModel:GetService(name)
		end,
	}

	local folder: any = roblox.Instance.new("Folder")
	folder.Name = "Client"
	folder.Parent = replicated

	local timingModule: any = roblox.Instance.new("ModuleScript")
	timingModule.Name = "RevealTiming"
	timingModule.Parent = folder

	local configModule: any = roblox.Instance.new("ModuleScript")
	configModule.Name = "Config"
	configModule.Parent = folder

	local files: { [any]: string } = { [timingModule] = TIMING, [configModule] = CONFIG }

	-- Tread is required for its types alone, so an empty table answers it
	local results: { [any]: any } = {
		[tread] = {},
		[tread.Client.Interpolate] = interpolate,
		[replicated.Shared.Network.Client] = network,
	}

	-- The module's os.clock is the case's clock, so no answer rests on the wall clock
	local caseOs: any = {
		clock = function (): number
			return clock.now
		end,
	}

	--[[
	    A require that runs the module and its config once each in a scope of
	    the stand-ins, hands back each stand-in, and sends the rest to the mount
	--]]

	local function loadModule(target: any): any
		local result: any = results[target]
		if result ~= nil then
			return result
		end

		local path: string? = files[target]
		if not path then
			return loaded.require(target)
		end

		local scope: { [string]: any } =
			{ game = moduleGame, script = target, require = loadModule, task = task, os = caseOs }
		for name: string, value: any in roblox do
			if string.match(name, DATATYPE) then
				scope[name] = value
			end
		end

		local chunk: () -> any = luau.load(fs.readFile(path), { debugName = path, environment = scope })
		results[target] = chunk()

		return results[target]
	end

	local timing: any = loadModule(timingModule)

	--[[
	    Sets both clocks to an os.clock reading
	--]]

	local function at(now: number)
		clock.now = now
		clock.server = server(now)
	end

	rig = {
		config = loadModule(configModule).timing,
		player = player,
		steps = {},
		listening = {},
		reads = { pose = 0, server = 0, render = 0 },
		reports = {},
		poses = {},

		start = function ()
			timing.start(handle)

			-- The window attribute's listeners apart from any other attribute's
			local listening: { [string]: number } =
				{ reveal = #reveals, spawned = #spawned, despawned = #despawned, attribute = 0, others = 0 }
			for name: string, list: { Callback } in changes do
				local key: string = name == ATTRIBUTE and "attribute" or "others"
				listening[key] += #list
			end

			rig.listening = listening
		end,

		at = at,

		frame = function (now: number)
			at(now)
			for _, step: Step in rig.steps do
				step.run()
			end
		end,

		set = function (window: number?)
			attributes[ATTRIBUTE] = window
			for _, callback: Callback in changes[ATTRIBUTE] or {} do
				callback()
			end
		end,

		reveal = function (slot: number, kind: string, owner: any?)
			for _, callback: Callback in reveals do
				callback(slot, kind, owner, {}, nil)
			end
		end,

		spawn = function (slot: number, made: StandIn, owner: any?, kind: string?)
			local entry: { [string]: any } = { id = slot, kind = kind or "Player", player = owner, withheld = false }
			slots[slot] = entry
			for _, callback: Callback in spawned do
				callback(entry, made)
			end
		end,

		despawn = function (slot: number)
			local entry: { [string]: any }? = slots[slot]
			slots[slot] = nil
			for _, callback: Callback in despawned do
				callback(entry)
			end
		end,

		model = function (x: number, z: number, inside: boolean): StandIn
			return {
				PrimaryPart = { Position = roblox.Vector3.new(x, 0, z) },
				inside = inside,
				IsDescendantOf = function (self: StandIn, ancestor: any): boolean
					return self.inside and ancestor == workspace
				end,
			}
		end,
	}

	return rig
end

--[[
    Whether a report holds the event's ten values and every field wanted,
    each number within CLOSE, and if not why
--]]

function TimingRig.holds(got: Report?, wanted: Report): (boolean, string)
	if not got then
		return false, "none came"
	elseif got.count ~= #FIELDS then
		return false, `it fired {got.count} values, not {#FIELDS}`
	end

	for _, field: string in FIELDS do
		local want: any = wanted[field]
		local value: any = got[field]

		local off: boolean = false
		if type(want) == "number" then
			off = type(value) ~= "number" or math.abs(value - want) > CLOSE
		elseif want ~= nil then
			off = value ~= want
		end

		if off then
			return false, `its {field} was {value}, not {want}`
		end
	end

	return true, "it held every field wanted"
end

return TimingRig
