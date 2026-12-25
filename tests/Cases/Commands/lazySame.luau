--[[
    A seeded stream of Moves gives the same reports, commands, presses and
    acknowledgments with lazy decode on as off, with no game fields, the
    fixture game's 10 to 18 B and 64 B
--]]

--!strict
local Environment = require("../../Environment")
local Game = require("../../Fixtures/Codec/Game")
local Stream = require("../../Fixtures/Commands/Stream")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local BOT: string = "Bot" -- The bot each Commands hears from
local BOT_RTT: number = 0.1 -- Seconds the bot's connection reports
local SEED: number = 4721
local WRAP: number = 2 ^ 16 -- A tick Commands takes is a u16

-- The reports a stream must raise to show it reached each path, the late shots only where the game declares shots
local KINDS: { string } = { "ahead", "late", "moveTamper", "schema", "standIn", "gap" }
local SHOT_KINDS: { string } = { "ahead", "late", "lateShot", "moveTamper", "schema", "standIn", "gap" }

type Event = Stream.Event
type Wire = Stream.Wire

-- A Commands of its own, the bot it hears from and the reports it has fired
type Rig = {
	Commands: any,
	connection: any,
	heard: { string },
	kinds: { [string]: boolean },
}

-- Declarations a stream runs under, and the reports it must raise
type Setup = {
	name: string,
	fields: { [string]: any },
	kinds: { string },
}

local SETUPS: { Setup } = {
	{
		name = "no game fields",
		fields = { command = {}, rules = {}, server = {}, slot = {}, held = {} },
		kinds = KINDS,
	},
	{ name = "the fixture game's fields", fields = Game.fields, kinds = SHOT_KINDS },
	{
		name = "64 B of game fields",
		fields = { command = Game.largest.command, rules = {}, server = {}, slot = {}, held = {} },
		kinds = KINDS,
	},
}

-- A value's text, a table's keys in order, so two equal values read the same
local function serialize(value: any): string
	if type(value) ~= "table" then
		return tostring(value)
	end

	local keys: { any } = {}
	for key: any in value do
		table.insert(keys, key)
	end

	table.sort(keys, function (a: any, b: any): boolean
		return tostring(a) < tostring(b)
	end)

	local parts: { string } = {}
	for _, key: any in keys do
		table.insert(parts, `{key}={serialize(value[key])}`)
	end

	return `[{table.concat(parts, ",")}]`
end

-- A fresh Commands started over the declarations and timed on clock, with lazy decode set and its bot's connection
local function build(fields: { [string]: any }, lazy: boolean, clock: () -> number): Rig
	local globals: any = Environment.load(GLOBALS)
	local tread: any = globals.game:GetService("ReplicatedStorage").Packages.Tread
	local example: any = globals.require(globals.game:GetService("ServerScriptService").Fixtures.Config.Example)
	local Commands: any = globals.require(tread.Server.Commands)
	local Connections: any = globals.require(tread.Server.Connections)
	local made: Rig = { Commands = Commands, connection = nil, heard = {}, kinds = {} }

	globals.require(tread.Server.Reports).connect(function (_: any, kind: string, measurement: number | string)
		table.insert(made.heard, `{kind} {measurement}`)
		made.kinds[kind] = true
	end)

	Commands.start(example.shared(), globals.require(tread.Codec.Fields).compile(fields))
	Commands.setClock(clock)
	Commands.useLazy(lazy)
	Connections.start(example.server().rewind.rttSmoothing, { rtt = BOT_RTT })
	made.connection = Connections.add({ Name = BOT })

	return made
end

-- Runs one turn of the stream on a rig, and gives what came of it with the reports it fired
local function apply(rig: Rig, event: Event): string
	local Commands: any = rig.Commands
	local connection: any = rig.connection
	local line: string

	local tick: number? = event.tick
	if tick then
		local command: any, standIn: boolean, wait: number = Commands.take(connection, tick % WRAP)
		line = `take {tick}: {standIn} {wait} {serialize(command)}`
	else
		local wires: { Wire } = {}
		for _, wire: Wire in event.wires do
			table.insert(wires, Stream.copy(wire))
		end

		Commands.receive(connection, event.command, event.acknowledged, event.received, event.delay, wires)

		local acknowledged: number, received: number = Commands.acknowledged(connection)
		local look: any = Commands.look(connection)
		local seen: string = look and `{look.x} {look.y} {look.z}` or "none"
		line = `move: {acknowledged} {received} {Commands.delay(connection)} {Commands.depth(connection)} {seen}`
	end

	local heard: string = table.concat(rig.heard, "; ")
	table.clear(rig.heard)

	return `{line} | {heard}`
end

return function (): (boolean, string | nil)
	local packer: any = Environment.load(GLOBALS)
	local tread: any = packer.game:GetService("ReplicatedStorage").Packages.Tread
	local example: any = packer.require(packer.game:GetService("ServerScriptService").Fixtures.Config.Example)
	local Fields: any = packer.require(tread.Codec.Fields)
	local Constants: any = packer.require(tread.Constants)
	local rate: number = example.shared().rates.simulation

	for index: number, setup: Setup in SETUPS do
		math.randomseed(SEED + index)
		local events: { Event } = Stream.events(Fields, Constants, Fields.compile(setup.fields), rate)

		local now: number = 0
		local function clock(): number
			return now
		end

		local on: Rig = build(setup.fields, true, clock)
		local off: Rig = build(setup.fields, false, clock)

		for step: number, event: Event in events do
			now = event.clock

			local lazy: string = apply(on, event)
			local eager: string = apply(off, event)
			if lazy ~= eager then
				return false, `With {setup.name}, step {step}: lazy decode on gave "{lazy}", off gave "{eager}"`
			end
		end

		if on.Commands.skipped() == 0 then
			return false, `With {setup.name}, lazy decode passed over no command, so the stream proved nothing`
		elseif off.Commands.skipped() ~= 0 then
			return false, `With {setup.name}, lazy decode off passed over {off.Commands.skipped()} commands`
		end

		for _, kind: string in setup.kinds do
			if not off.kinds[kind] then
				return false, `With {setup.name}, the stream never raised a {kind} report, so it missed that path`
			end
		end
	end

	return true, nil
end
