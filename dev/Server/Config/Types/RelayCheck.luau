--[[
    The relay check's types: the copies it drives and what they start with,
    a layout's plan and summary, a run's records, and the state one layout's
    check hands to each of its steps
--]]

--!strict
local ServerScriptService = game:GetService("ServerScriptService")

local Config = require(ServerScriptService.Server.Config.RelayCheck)

export type Key = { Name: string }
export type Generator = () -> number

-- One copy of the relay as the check drives it, its modules each its own, required from clones of its own
export type Copy = {
	Relay: any,
	Slots: any,
	Taps: any,
	State: any,
	Fields: any,
	Constants: any,
	Sequence: any,
	Block: any,
}

-- What both copies start with: the game's tables, copy B's workers and round timeout, and a call once B has started
export type Settings = {
	shared: any,
	server: any,
	workers: number,
	timeout: number,
	started: () -> (),
}

-- What one copy sent, asked and tapped in one run, each list by the name of the viewer it went to or came from, in
-- order, and its answers to the queries after the run, by what was asked
export type Record = {
	blocks: { [string]: { string } },
	withheld: { [string]: { string } },
	asks: { [string]: { string } },
	frames: { [string]: { string } },
	queries: { [string]: string },
}

-- A viewer of a layout: its name, where it starts, whether it owns a player body there, and the way it faces
export type Seat = {
	name: string,
	at: vector,
	owned: boolean,
	facing: number,
}

-- A body with no viewer
export type Body = {
	kind: string,
	at: vector,
}

-- One event as a plan runs it, about a seat by its index, with any other seat
export type Step = {
	event: string,
	seat: number,
	other: number?,
}

-- One layout ready to run: its seats, the moderator's last among them, its bodies, and each run's events
export type Plan = {
	name: string,
	layout: Config.Layout,
	seats: { Seat },
	bodies: { Body },
	before: { [number]: { Step } }, -- Each run's events before it
	after: { [number]: { Step } }, -- And its calls in the window after it
	moderator: number?, -- The moderator's seat, nil in a layout with none
}

-- What a layout's runs reached on the serial copy, and every mismatch found
export type Summary = {
	layout: string,
	runs: number,
	blocks: number,
	withheld: number,
	frames: number,
	asks: number,
	reveals: number,
	hides: number,
	held: number, -- The candidates the serial copy's turns held outside their viewer's crowd cap, through the last run
	calls: { [string]: number }, -- Each of the relay's members called between runs, by name
	mismatches: { string }, -- The first LISTED found
	found: number,
}

-- One copy as a layout runs it
export type Side = {
	copy: Copy,
	record: Record,
}

-- A viewer's client as the serial copy's blocks reach it, which its acknowledgments come from
export type Client = {
	newest: number,
	received: { [number]: boolean },
}

-- One part of a run's records the comparison walks, each list by name, and whether its lists are read as sets
export type Part = {
	name: string,
	serial: { [string]: { string } },
	workers: { [string]: { string } },
	set: boolean,
}

-- One layout's check as it runs: its plan and settings, both copies, and what every step of it reads and writes
export type Check = {
	plan: Plan,
	layout: Config.Layout,
	settings: Settings,
	wait: () -> (), -- Yields between each look at copy B's workers and rounds
	summary: Summary,
	serial: Side,
	workers: Side,
	sides: { Side },
	names: { [Key]: string },
	hidden: { [Key]: { [number]: boolean } },
	traffic: { [Key]: number },
	clients: { [Key]: Client },
	states: { [number]: any },
	commands: { [number]: any },
	viewers: { any },
	seated: { any }, -- Each seat's viewer, by its seat's index
	everyone: { Key },
	top: number, -- The highest slot taken
	tick: number,
	random: Generator,
	scratch: any, -- A block the serial copy's sends are read into
}

return {}
