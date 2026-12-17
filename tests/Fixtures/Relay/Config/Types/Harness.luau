--[[
    The relay harness's types: what each client read and the calls of its
    passed port, and its instance type, its fields and the methods each of
    its files defines, one part per file
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Tread = Packages.Tread
local Block = require(Tread.Codec.Block)
local Change = require(Tread.Codec.Change)
local Fields = require(Tread.Codec.Fields)
local Record = require(Tread.Codec.Record)
local Relay = require(Tread.Server.Relay)
local Slots = require(Tread.Server.Slots)
local State = require(Tread.Step.State)

type Kind = Slots.Kind
type State = State.State
type Values = State.Values
type Viewer = Relay.Viewer

-- A look entry as a client read it, each part present as its packed bytes
export type Look = {
	slot: number,
	generation: number,
	look: string?,
	held: string?,
}

-- One withheld block as a client read it
export type Withheld = {
	sequence: number,
	tick: number,
	size: number,
	looks: { Look },
	records: { Record.Record },
}

-- A reveal's past records as a client read them, oldest first: each one's age in relay ticks and its 16 B
export type Past = {
	slot: number,
	ages: { number },
	raws: { string },
}

-- A change record as a client read it: whose it is, its base and its bytes as sent
export type Delta = {
	slot: number,
	base: number,
	bytes: string,
}

-- What one client read in one run
export type Seen = {
	sizes: { number }, -- Each block's bytes, a lost one included
	lost: number,
	sequences: { number }, -- Each block's sequence, a lost one's left out
	reveals: { Block.Reveal },
	pasts: { Past }, -- Each reveal's past, in the order of reveals, empty for a reveal with none
	hides: { Block.Hide },
	looks: { Look },
	footsteps: { Block.Footstep },
	records: { Record.Record }, -- Whole records, then each block's changes as the records they decode to
	raws: { string }, -- Each of those records' 16 B
	changes: { Delta }, -- The change records among them
	blocks: { { reveals: { number }, looks: { number }, records: { number } } }, -- The slots in each block read
	withheld: { Withheld }, -- Each withheld block read
}

-- One simulated viewer's client
export type Client = {
	viewer: Viewer,
	lose: number, -- The blocks still to come that are lost in transit
	lag: number, -- The runs its acknowledgment takes to reach the relay, 0 for at once
	sent: { { newest: number, mask: number } }, -- The acknowledgments on their way, oldest first
	newest: number, -- The newest sequence read, 0 for none
	received: { [number]: boolean },
	drawn: { [number]: { generation: number, kind: Block.Kind } }, -- What it draws, by slot, from reveals and hides
	store: Change.Store, -- The records it read of the last 32 relay ticks, which each change is decoded against
	seen: Seen,
}

export type Network = {
	server: any,
	client: any,
	mock: any,
	player: any,
}

-- One call of anti-ESP's passed port for a viewer the relay's budget left: the viewer table, its key, and its slots
-- copied as they came
export type Passed = {
	viewer: Viewer,
	key: any,
	slots: { number },
	count: number,
}

export type Fields = {
	layout: Fields.Layout,
	limits: { lean: number, headCone: number },
	states: { [number]: State },
	commands: { [number]: State.Command },
	platforms: { [number]: vector }?, -- Each platform's place at the tick, handed to each run
	viewers: { Viewer },
	clients: { [any]: Client },
	hidden: { [any]: { [number]: boolean } },
	reasons: { [any]: { [number]: string } }, -- The send reason anti-ESP gives for a pair, Clear where none is set
	traffic: number,
	tick: number,
	sends: { { any } }, -- The keys each block went to this run, one list a send
	withheldSends: { { any } }, -- And each withheld block
	network: Network?,
	pool: any, -- The stand-in pool the relay's workers run in, nil without workers
	kinds: buffer, -- Anti-ESP's answers' kinds and teams, the same every run
	teams: buffer,
	reads: number, -- The stand-in clock's reads since start, each moving it on by step from now
	now: number,
	step: number,
	passed: { Passed }, -- Each call of the passed port this run, in call order
}

export type Own = {
	viewer: (self: Harness, name: string) -> Client,
	watch: (self: Harness, client: Client, target: Client?) -> (),
	run: (self: Harness) -> (),
	runs: (self: Harness, count: number) -> (),
}

export type Bodies = {
	spawn: (self: Harness, kind: Kind, position: vector) -> number,
	despawn: (self: Harness, slot: number) -> (),
	hide: (self: Harness, client: Client, slot: number, hidden: boolean) -> (),
	_answers: (
		self: Harness,
		viewers: { Viewer }
	) -> { kinds: buffer, teams: buffer, visible: buffer, quiet: buffer },
	reason: (self: Harness, client: Client, slot: number, reason: string) -> (),
}

export type Reads = {
	_deliver: (self: Harness, keys: { any }, data: buffer) -> (),
	_withhold: (self: Harness, keys: { any }, data: buffer) -> (),
	_receive: (self: Harness, key: any, data: buffer) -> (),
	_keep: (self: Harness, client: Client, data: buffer, at: number, slots: { number }) -> (),
	_readWithheld: (self: Harness, key: any, data: buffer) -> (),
	pack: (self: Harness, list: "slot" | "held", values: Values) -> string,
	find: (entries: { any }, slot: number) -> any,
	count: (entries: { { slot: number } }, slot: number) -> number,
	withheld: (client: Client) -> ({ Record.Record }, { Look }),
}

export type Harness = Fields & Own & Bodies & Reads

return {}
