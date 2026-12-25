--[[
    A staff scenario's testbed types: what a driven bot sends, what one tick
    held, one teleport's run, and its instance type, its fields and the
    methods each of its files defines, one part per file
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)
local Volt = require(Packages.Volt)

-- What a driven bot sends each tick, a table its scenario changes as it goes
export type Inputs = {
	forward: number, -- The move axes, each -1 to 1
	right: number,
	yaw: number, -- Radians, the step's: along -Z at 0 and -X at a quarter turn
	sprint: boolean,
	crouch: boolean,
	jump: boolean?, -- Not pressed while nil
}

-- What a character's state and intake held on one tick, copied out of the state's own table
export type Snapshot = {
	root: Vector3,
	facing: number,
	velocity: Vector3,
	epoch: number,
	platform: number,
	queued: number, -- Commands waiting in its intake for the ticks after the newest it stepped
}

-- One teleport's run, as testbed:teleport gives it back
export type Landing = {
	before: Snapshot, -- On the tick before the call
	at: CFrame, -- The last destination called, where it should land
	scheduled: number, -- The tick the call ran on, unwrapped
	after: Snapshot?, -- As the landing left it, before any step
	landed: number?, -- The tick it landed on
	heard: number, -- How many times onTeleported was called for it
}

-- The dev game's simulation and relay rates, in ticks a second
export type Rates = { simulation: number, relay: number }

export type Fields = {
	_server: Tread.Server,
	_rates: Rates,
	_name: string,
	_center: Vector3,
	_folder: Folder,
	_targets: number, -- What getAll gave before the run
	_teardowns: { () -> () }, -- Each run by clean, newest first
	_ended: { [Tread.Character]: boolean }, -- The characters the run destroyed itself
}

export type Own = {
	part: (self: Testbed, name: string, size: Vector3, cframe: CFrame, canCollide: boolean) -> Part,
	place: (self: Testbed, offset: Vector3, yaw: number) -> CFrame,
	bot: (self: Testbed, name: string, at: CFrame, inputs: Inputs?) -> Tread.Character,
	bare: (self: Testbed, name: string) -> Volt.Bot,
	plain: (self: Testbed, name: string, at: CFrame) -> Tread.Character,
	delete: (self: Testbed, character: Tread.Character) -> (),
	own: (self: Testbed, teardown: () -> ()) -> (),
	real: (self: Testbed) -> (Player?, Tread.Character?),
	clean: (self: Testbed) -> { string },
}

export type Waits = {
	heartbeat: (self: Testbed) -> any,
	_ticking: (self: Testbed, each: (tick: number, resolve: (...any) -> ()) -> ()) -> any,
	waitFor: (self: Testbed, what: string, done: (tick: number) -> boolean, seconds: number) -> any,
	ticks: (self: Testbed, count: number) -> any,
	sample: (self: Testbed, count: number, check: (relayTick: number) -> string?) -> any,
	teleport: (
		self: Testbed,
		character: Tread.Character,
		destinations: (before: Snapshot) -> { CFrame },
		seconds: number
	) -> any,
}

export type Testbed = Fields & Own & Waits

return {}
