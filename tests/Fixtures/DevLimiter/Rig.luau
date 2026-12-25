--[[
    The dev server's frame limiter loaded fresh for a case in a stand-in game
    the case drives, keeping what the limiter publishes and prints, and a
    check of a window's figures against the ones a case expects
--]]

--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes
local serde = require("@lune/serde")

local LIMITER: string = "dev/Server/Limiter/init.luau"
local HISTOGRAM: string = "dev/Server/Limiter/Histogram.luau"
local CONFIG: string = "dev/Server/Config/Limiter.luau"
local START: number = 1000 -- Where the stand-in clock starts, in seconds
local STEP: number = 1.234e-6 -- Seconds the stand-in clock moves on at each read, so no two reads match
local MILLISECONDS_PER_SECOND: number = 1000
local TOLERANCE: number = 1e-6 -- How far a figure may read from the one expected, for float error

export type Rig = {
	limiter: any, -- The Limiter, loaded in this rig's game
	histogram: any, -- The Histogram class, loaded the same way
	config: any, -- The limiter's settings
	storage: any, -- The stand-in game's ServerStorage
	printed: { string }, -- Each line the Limiter printed, in order
	step: number, -- STEP, for a case's bounds
	start: (running: () -> string?) -> (), -- Limiter.start
	preAnimation: () -> (),
	heartbeat: (deltaMs: number, spill: boolean?) -> (), -- Then a flush, held when its stamp spills past a PreAnimation
	flush: () -> (), -- Runs every deferred thread in the order queued, those they queue included
	advance: (ms: number) -> (), -- Moves the clock on with no read
	heartbeatTime: (ms: number) -> (), -- Sets Stats.HeartbeatTime
	connect: (handler: () -> (), before: boolean) -> (), -- A Heartbeat handler, before every one connected or after
	now: () -> number, -- The clock's next read, without moving it
	drift: (seconds: number) -> (), -- How far time() runs ahead of the clock from now on
	made: () -> number, -- table.create's calls so far, which the stand-in gcinfo() gives as the heap
	connected: () -> (number, number), -- The handlers connected to PreAnimation and to Heartbeat
}

type Handler = (...any) -> ()

local Rig = {}

-- A stand-in event whose Connect keeps each handler in the list given
local function event(handlers: { Handler }): any
	return {
		Connect = function (_: any, handler: Handler)
			table.insert(handlers, handler)
		end,
	}
end

-- Calls each handler in the order it connected
local function fire(handlers: { Handler }, ...: any)
	for _, handler: Handler in handlers do
		handler(...)
	end
end

--[[
    A stand-in game with the limiter's modules loaded and its clock at
    START. Each clock read moves it on by STEP, time() reads it plus the
    drift set, and task.defer queues its thread until a flush runs it
--]]

function Rig.new(): Rig
	local now: number = START
	local drift: number = 0
	local deferred: { () -> () } = {}
	local made: number = 0
	local printed: { string } = {}
	local preAnimations: { Handler } = {}
	local heartbeats: { Handler } = {}
	local stats: { HeartbeatTime: number } = { HeartbeatTime = 0 }
	local storage: any = roblox.Instance.new("DataModel"):GetService("ServerStorage")
	local configKey: { [string]: any } = {} -- What the limiter requires its settings by
	local histogramKey: { [string]: any } = {}

	local services: { [string]: any } = {
		HttpService = {
			JSONEncode = function (_: any, value: any): string
				return serde.encode("json", value)
			end,
		},
		RunService = { PreAnimation = event(preAnimations), Heartbeat = event(heartbeats) },
		ServerScriptService = { Server = { Config = { Limiter = configKey } } },
		ServerStorage = storage,
		Stats = stats,
	}

	local tables: any = table.clone(table)
	tables.create = function (count: number, value: any): { any }
		made += 1

		return table.create(count, value)
	end

	local scope: { [string]: any } = {
		game = {
			GetService = function (_: any, name: string): any
				return services[name]
			end,
		},
		script = { Histogram = histogramKey },
		Instance = roblox.Instance,
		table = tables,
		os = {
			clock = function (): number
				local read: number = now
				now += STEP

				return read
			end,
		},
		task = {
			defer = function (thread: () -> ())
				table.insert(deferred, thread)
			end,
		},
		time = function (): number
			return now + drift
		end,
		gcinfo = function (): number
			return made
		end,
		print = function (line: string)
			table.insert(printed, line)
		end,
	}

	-- Runs a limiter file once in the rig's scope and gives what it returns
	local function load(path: string): any
		local chunk: () -> any = luau.load(fs.readFile(path), { debugName = path, environment = scope })

		return chunk()
	end

	local config: any = load(CONFIG)
	local histogram: any = load(HISTOGRAM)

	scope.require = function (target: any): any
		if target == configKey then
			return config
		elseif target == histogramKey then
			return histogram
		end

		error("The rig mounts no other module")
	end

	local limiter: any = load(LIMITER)

	local function flush()
		while #deferred > 0 do
			local thread: () -> () = table.remove(deferred, 1) :: () -> ()
			thread()
		end
	end

	return {
		limiter = limiter,
		histogram = histogram,
		config = config,
		storage = storage,
		printed = printed,
		step = STEP,

		start = function (running: () -> string?)
			limiter.start(running)
		end,

		preAnimation = function ()
			fire(preAnimations)
		end,

		heartbeat = function (deltaMs: number, spill: boolean?)
			fire(heartbeats, deltaMs / MILLISECONDS_PER_SECOND)

			if not spill then
				flush()
			end
		end,

		flush = flush,

		advance = function (ms: number)
			now += ms / MILLISECONDS_PER_SECOND
		end,

		heartbeatTime = function (ms: number)
			stats.HeartbeatTime = ms / MILLISECONDS_PER_SECOND
		end,

		connect = function (handler: () -> (), before: boolean)
			table.insert(heartbeats, before and 1 or #heartbeats + 1, handler)
		end,

		now = function (): number
			return now
		end,

		drift = function (seconds: number)
			drift = seconds
		end,

		made = function (): number
			return made
		end,

		connected = function (): (number, number)
			return #preAnimations, #heartbeats
		end,
	}
end

--[[
    The first figure in expected that a summary, or its JSON decoded, reads
    otherwise, named by its path, or nil when each matches. A number reads
    within TOLERANCE and a name exactly
--]]

function Rig.mismatch(summary: { [string]: any }, expected: { [string]: any }, path: string): string?
	for key: string, want: any in expected do
		local got: any = summary[key]
		local at: string = `{path}.{key}`

		if type(want) == "table" then
			if type(got) ~= "table" then
				return `{at} is missing`
			end

			local wrong: string? = Rig.mismatch(got, want, at)
			if wrong then
				return wrong
			end
		elseif type(want) == "string" then
			if got ~= want then
				return `{at} read {got}, not {want}`
			end
		elseif type(got) ~= "number" or math.abs(got - want) > TOLERANCE then
			return `{at} read {got}, not {want}`
		end
	end

	return nil
end

return Rig
