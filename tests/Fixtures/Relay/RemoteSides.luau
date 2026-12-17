--[[
    The remote case's two relay environments, each started on the example's
    tables and logging its sends and asks, the model of anti-ESP's answers
    both read with its two rules, and the types the case's fixtures share
--]]

--!strict
local Environment = require("../../Environment")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local WORKERS: number = 2
local SLOTS: number = 4096 -- Constants.SLOTS

-- Anti-ESP's kinds as AntiEsp.answers gives them
local FREE: number = 0
local PLAYER: number = 1
local LYING: number = 2
local NPC: number = 3

-- What anti-ESP's answers come from on both sides: each slot's kind and team, and each viewer's hidden and quiet slots
export type Model = {
	kinds: { [number]: number },
	teams: { [number]: number },
	hidden: { [any]: { [number]: boolean } },
	quiet: { [any]: { [number]: boolean } },
	traffic: { [any]: number },
	top: number, -- The highest slot taken
}

-- One relay's environment and what it sent, asked and tapped this run, in order
export type Side = {
	name: string,
	globals: any,
	Relay: any,
	Slots: any,
	Taps: any,
	log: { string },
	frames: { [string]: { string } },
}

-- A client of the serial side, which reads every block it is sent
export type Client = {
	newest: number,
	received: { [number]: boolean },
}

-- The front's part around the stand-in workers, in place of its Turn
export type Front = {
	real: any, -- A Turn of its own VM, whose world the front's walk fills
	stub: { [string]: any }, -- What the front requires as its Turn
	overrides: { [string]: any }, -- What the workers' side loads in place of each module the front stands in for
	Wire: any,
	Taps: any,
	pool: any,
	ports: any,
	homes: { [any]: number },
	pinned: { [any]: number },
	views: { number },
	ids: { [any]: number },
	keys: { [number]: any },
	nextId: number,
	copies: { [any]: any },
	stale: { [any]: boolean }, -- The copies started again empty when their worker next sends their view whole
	resent: number, -- The views brought into an empty copy
	calls: { any },
	queued: { [number]: number }, -- Each call kind queued so far
	heard: { [any]: number },
	watching: { [any]: any },
	header: { [string]: number },
	tuning: any, -- The bands the front's last begin handed its Turn, which each shared hand-in carries
	snapshot: { lookVersions: buffer, lookLives: buffer, invisible: buffer, heldVersions: buffer },
	readers: { any },
	round: number,
	totals: { number },
	index: { [any]: number },
	expected: { [number]: number },
	answerFrom: { [number]: { number } },
	placeOf: { [number]: number },
	observed: { any },
	model: Model,
	turned: { number }, -- The turns each worker ran
	marked: number, -- The asks the workers sent back as marks
	quietAsks: number, -- And those sent as asks though their quiet bit was set
}

local RemoteSides = {}

-- The values the case and its other fixtures share, each binding the ones it reads
RemoteSides.workers = WORKERS
RemoteSides.slots = SLOTS
RemoteSides.free = FREE
RemoteSides.player = PLAYER
RemoteSides.lying = LYING
RemoteSides.npc = NPC

--[[
    Whether anti-ESP's stand-in rule hides a slot from a viewer
--]]

local function hides(model: Model, viewer: any, slot: number): boolean
	local kind: number = model.kinds[slot] or FREE
	if kind == FREE or kind == NPC then
		return false
	end

	local own: number? = viewer.slot
	local team: number? = model.teams[slot]
	if kind == PLAYER and own ~= nil and team ~= nil and model.teams[own] == team then
		return false
	end

	local hidden: { [number]: boolean }? = model.hidden[viewer.key]

	return hidden ~= nil and hidden[slot] == true
end

--[[
    Whether a worker must send its ask about a slot back as a mark: its
    quiet bit set, and the slot neither free, an NPC nor a player carrying
    the team of the viewer's own slot, which go as asks whatever their bits
--]]

function RemoteSides.marks(model: Model, viewer: any, slot: number): boolean
	local kind: number = model.kinds[slot] or FREE
	if kind == FREE or kind == NPC then
		return false
	end

	local own: number? = viewer.slot
	local team: number? = model.teams[slot]
	if kind == PLAYER and own ~= nil and team ~= nil and model.teams[own] == team then
		return false
	end

	local quiet: { [number]: boolean }? = model.quiet[viewer.key]

	return quiet ~= nil and quiet[slot] == true
end

--[[
    The names of keys, in order, each the name its key was made with
--]]

local function label(keys: { any }, count: number?): string
	local names: { string } = {}
	for index: number = 1, count or #keys do
		names[index] = keys[index].Name or "?"
	end

	return table.concat(names, ",")
end
RemoteSides.label = label

--[[
    One relay's environment, started on the example's tables, logging every
    send and ask, and feeding clients
--]]

function RemoteSides.side(name: string, model: Model, clients: { [any]: Client }?, overrides: { [string]: any }?): Side
	local globals: any = Environment.load(GLOBALS, overrides)
	local tread: any = globals.game:GetService("ReplicatedStorage").Packages.Tread
	local Example: any = globals.require(globals.game:GetService("ServerScriptService").Fixtures.Config.Example)
	local sharedTable: any = Example.shared()
	local server: any = Example.server()
	local layout: any = globals.require(tread.Codec.Fields).compile(sharedTable.fields)
	local Sequence: any = globals.require(tread.Codec.Sequence)

	local self: Side = {
		name = name,
		globals = globals,
		Relay = globals.require(tread.Server.Relay),
		Slots = globals.require(tread.Server.Slots),
		Taps = globals.require(tread.Server.Taps),
		log = {},
		frames = {},
	}

	self.Slots.start(server.slots.reserve)

	--[[
	    Logs a block sent to keys, and has each of their clients read it
	--]]

	local function send(keys: { any }, data: buffer)
		table.insert(self.log, `block {label(keys)} {buffer.tostring(data)}`)

		if clients then
			local sequence: number = buffer.readu16(data, 0)
			for _, key: any in keys do
				local client: Client = clients[key]
				client.received[sequence] = true
				if client.newest == 0 or Sequence.difference(sequence, client.newest) > 0 then
					client.newest = sequence
				end
			end
		end
	end

	--[[
	    Logs a block of withheld records sent to keys
	--]]

	local function sendWithheld(keys: { any }, data: buffer)
		table.insert(self.log, `withheld {label(keys)} {buffer.tostring(data)}`)
	end

	--[[
	    A key's other traffic, in bytes a second, from the model
	--]]

	local function traffic(key: any): number
		return model.traffic[key] or 0
	end

	--[[
	    Logs an ask, and answers it by anti-ESP's stand-in rule
	--]]

	local function isHidden(viewer: any, slot: number): boolean
		table.insert(self.log, `ask {viewer.key.Name} {slot}`)

		return hides(model, viewer, slot)
	end

	self.Relay.start({ shared = sharedTable, server = server, layout = layout }, send, sendWithheld, traffic, isHidden)
	self.Taps.start({
		layout = layout,
		wearing = self.Relay.wearing,
		reason = function (key: any, slot: number): string
			local hidden: { [number]: boolean }? = model.hidden[key]
			if hidden and hidden[slot] then
				return "Hidden"
			end

			return "Clear"
		end,
	})

	return self
end

return RemoteSides
