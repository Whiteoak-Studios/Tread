--[[
    The bot panel's types: what a spawn ask meets, what a window reads, and
    the functions each of its files defines, one part per file, with the
    table the module returns, their join
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Tick = require(Packages.Tread.Server.Tick)

-- How a spawn's bots move, as the botSpawn event names it
export type Behavior = "Idle" | "Walk" | "Sprint"

-- What a spawn ask meets on the server
export type State = {
	running: string?, -- The live run going, nil while none is
	building: boolean, -- Whether a spawn is still building its bots
	made: number, -- The panel's bots on the server
	foreign: number, -- Bots a run made on the server
}

-- The server's numbers over one window, each time in milliseconds
export type Read = {
	rate: number, -- Heartbeats a second
	frameMedian: number,
	frameHigh: number,
	ticks: number, -- Ticks run
	totalMedian: number, -- The tick stages' summed time a tick
	totalHigh: number,
	stages: { [string]: number }, -- Each shown stage's high end over its own runs, for the stages the tick has
}

-- The relay's finishes over one window, on a server started with workers: their ring, its head as the window opened,
-- and the newest tick whose work is all done
export type Finished = {
	ring: Tick.Ring,
	head: number,
	through: number,
}

export type Own = {
	refusal: (state: State, count: number) -> string?,
	holds: () -> boolean,
	start: (running: () -> string?) -> (),
}

export type Window = {
	read: (
		frames: { number },
		elapsed: number,
		stages: { Tick.Stage },
		heads: { [string]: number },
		ticks: number,
		finished: Finished?
	) -> Read,
	describe: (read: Read, heartbeatTime: number, real: number, bots: number) -> string,
	splitLine: (
		on: boolean,
		flags: { number },
		ticks: number,
		sendLag: number,
		inProcess: number,
		views: { number }
	) -> string,
}

export type BotPanel = {
	refusal: index<Own, "refusal">,
	holds: index<Own, "holds">,
	start: index<Own, "start">,
	read: index<Window, "read">,
	describe: index<Window, "describe">,
	splitLine: index<Window, "splitLine">,
}

return {}
