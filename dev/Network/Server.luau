--[[
    The server module Volt 0.1.0 generated from Dev.volt: a writer per
    message this side sends, a reader per message it hears, the schema
    table the runtime starts from and the API a game calls. Generated code:
    change the schema and run volt again rather than editing this file
--]]

--!strict
--!native
--!optimize 2
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Volt = require(ReplicatedStorage.Packages.Volt)

export type Ghost = { slot: number, x: number, y: number, z: number, vx: number, vy: number, vz: number }

type Bot = Volt.Bot

export type ServerEvent<A...> = {
	fire: (player: Player | Bot, A...) -> (),
	fireAll: (A...) -> (),
	fireList: (players: { Player | Bot }, A...) -> (),
	fireExcept: (player: Player | Bot, A...) -> (),
	fireSet: (players: { [Player | Bot]: true }, A...) -> (),
}

export type ServerListener<A...> = {
	on: (listener: (player: Player | Bot, A...) -> ()) -> () -> (),
	iter: () -> () -> (number, Player | Bot, A...),
}

export type ServerPolling<A...> = { iter: () -> () -> (number, Player | Bot, A...) }

export type ServerFunction<A..., R...> = {
	on: (handler: (player: Player | Bot, A...) -> R...) -> () -> (),
}

export type Exported<T> = {
	write: (value: T) -> (buffer, { any }?),
	read: (packet: buffer, side: { any }?) -> T,
}

local runtime: Volt.Runtime
local beginReliable: (number) -> (number, buffer)
local trimReliable: (number) -> ()
local refuseReliable: (string) -> never
local beginUnreliable: (number) -> (number, buffer)
local trimUnreliable: (number) -> ()
local refuseUnreliable: (string) -> never
local markUnreliable: () -> ()

local RUNREPORT_STATE: { "Refused" | "Running" | "Piece" | "Passed" | "Failed" | "Queue" | "Kept" | "Report" } = { "Refused", "Running", "Piece", "Passed", "Failed", "Queue", "Kept", "Report" }

local BOTSPAWN_BEHAVIOR: { "Idle" | "Walk" | "Sprint" } = { "Idle", "Walk", "Sprint" }

local REVEALDRAWN_KIND: { "Drawn" | "Undrawn" | "Steady" } = { "Drawn", "Undrawn", "Steady" }

local function readpress(player: (Player | Bot)?, packet: buffer, cursor: number, _: { any }, sideCursor: number, length: number): (number, number)
	if cursor + 1 > length then
		error("press: truncated")
	end

	local platform: number = buffer.readu8(packet, cursor)

	if platform < 1 or platform > 127 then
		error("press.platform: out of range")
	end

	cursor += 1

	return runtime:deliver(1, player, cursor, sideCursor, platform)
end

local function readcorrected(player: (Player | Bot)?, packet: buffer, cursor: number, _: { any }, sideCursor: number, length: number): (number, number)
	if cursor + 5 > length then
		error("corrected: truncated")
	end

	local flags: number = buffer.readu8(packet, cursor)
	local size: number = buffer.readf32(packet, cursor + 1)

	if size ~= size then
		error("corrected.size: out of range")
	end

	cursor += 5

	return runtime:deliver(2, player, cursor, sideCursor, size, bit32.btest(flags, 1))
end

local function readshot(player: (Player | Bot)?, packet: buffer, cursor: number, _: { any }, sideCursor: number, length: number): (number, number)
	if cursor + 3 > length then
		error("shot: truncated")
	end

	local flags: number = buffer.readu8(packet, cursor)
	local sequence: number = buffer.readu16(packet, cursor + 1)
	local target: number?
	cursor += 3

	if bit32.btest(flags, 1) then
		if cursor + 2 > length then
			error("shot.target: truncated")
		end

		local target_2: number = buffer.readu16(packet, cursor)
		cursor += 2
		target = target_2
	end

	return runtime:deliver(3, player, cursor, sideCursor, sequence, target)
end

local function writeshoot(slot_2: number)
	local offset: number, out: buffer = beginReliable(2)
	buffer.writeu8(out, offset, 1)

	if type(slot_2) ~= "number" or bit32.band(slot_2, 255) ~= slot_2 or slot_2 > 6 then
		refuseReliable("shoot.slot: expected u8(0..6)")
	end

	buffer.writeu8(out, offset + 1, slot_2)
end

local function writereport(kind: string, detail: string, dropped: number)
	local offset: number, out: buffer = beginReliable(87)
	buffer.writeu8(out, offset, 2)

	if type(kind) ~= "string" then
		refuseReliable("report.kind: expected string")
	end

	if #kind < 1 or #kind > 16 then
		refuseReliable("report.kind: length out of range")
	end

	buffer.writeu8(out, offset + 1, #kind - 1)

	if type(detail) ~= "string" then
		refuseReliable("report.detail: expected string")
	end

	if #detail > 64 then
		refuseReliable("report.detail: length out of range")
	end

	buffer.writeu8(out, offset + 2, #detail)

	if type(dropped) ~= "number" or bit32.band(dropped, 4294967295) ~= dropped then
		refuseReliable("report.dropped: expected u32")
	end

	buffer.writeu32(out, offset + 3, dropped)
	offset += 7
	buffer.writestring(out, offset, kind)
	offset += #kind
	buffer.writestring(out, offset, detail)
	offset += #detail
	trimReliable(offset)
end

local function writeclip(withheld: boolean, index: number, total: number, bytes: buffer)
	local offset: number, out: buffer = beginReliable(4102)
	buffer.writeu8(out, offset, 3)
	local flags: number = 0

	if type(withheld) ~= "boolean" then
		refuseReliable("clip.withheld: expected boolean")
	end

	flags += withheld and 1 or 0

	if type(index) ~= "number" or bit32.band(index, 255) ~= index or index < 1 then
		refuseReliable("clip.index: expected u8(1..255)")
	end

	buffer.writeu8(out, offset + 2, index)

	if type(total) ~= "number" or bit32.band(total, 255) ~= total or total < 1 then
		refuseReliable("clip.total: expected u8(1..255)")
	end

	buffer.writeu8(out, offset + 3, total)

	if type(bytes) ~= "buffer" then
		refuseReliable("clip.bytes: expected buffer")
	end

	if buffer.len(bytes) > 4096 then
		refuseReliable("clip.bytes: length out of range")
	end

	buffer.writeu16(out, offset + 4, buffer.len(bytes))
	buffer.writeu8(out, offset + 1, flags)
	offset += 6
	buffer.copy(out, offset, bytes)
	offset += buffer.len(bytes)
	trimReliable(offset)
end

local function readplayed(player: (Player | Bot)?, packet: buffer, cursor: number, _: { any }, sideCursor: number, length: number): (number, number)
	if cursor + 5 > length then
		error("played: truncated")
	end

	local flags: number = buffer.readu8(packet, cursor)
	local time: number = buffer.readf32(packet, cursor + 1)

	if time ~= time then
		error("played.time: out of range")
	end

	cursor += 5

	return runtime:deliver(4, player, cursor, sideCursor, time, bit32.btest(flags, 1))
end

local function readrun(player: (Player | Bot)?, packet: buffer, cursor: number, _: { any }, sideCursor: number, length: number): (number, number)
	if cursor + 1 > length then
		error("run: truncated")
	end

	local nameLength: number = 1 + buffer.readu8(packet, cursor)

	if nameLength > 32 then
		error("run.name: length out of range")
	end

	cursor += 1

	if cursor + nameLength > length then
		error("run.name: truncated")
	end

	local name: string = buffer.readstring(packet, cursor, nameLength)
	cursor += nameLength

	return runtime:deliver(5, player, cursor, sideCursor, name)
end

local function writerunReport(state: "Refused" | "Running" | "Piece" | "Passed" | "Failed" | "Queue" | "Kept" | "Report", text: string)
	local offset: number, out: buffer = beginReliable(4004)
	buffer.writeu8(out, offset, 4)
	local flags: number = 0
	local stateIndex: number = table.find(RUNREPORT_STATE, state) or 0

	if stateIndex == 0 then
		refuseReliable("runReport.state: expected enum { Refused, Running, Piece, Passed, Failed, Queue, Kept, Report }")
	end

	flags += stateIndex - 1

	if type(text) ~= "string" then
		refuseReliable("runReport.text: expected string")
	end

	if #text > 4000 then
		refuseReliable("runReport.text: length out of range")
	end

	buffer.writeu16(out, offset + 2, #text)
	buffer.writeu8(out, offset + 1, flags)
	offset += 4
	buffer.writestring(out, offset, text)
	offset += #text
	trimReliable(offset)
end

local function readclientCost(player: (Player | Bot)?, packet: buffer, cursor: number, _: { any }, sideCursor: number, length: number): (number, number)
	if cursor + 4 > length then
		error("clientCost: truncated")
	end

	local flags: number = buffer.readu8(packet, cursor)
	local labelLength: number = 1 + buffer.readu8(packet, cursor + 1)

	if labelLength > 64 then
		error("clientCost.label: length out of range")
	end

	local lineLength: number = 1 + buffer.readu16(packet, cursor + 2)

	if lineLength > 2048 then
		error("clientCost.line: length out of range")
	end

	cursor += 4

	if cursor + labelLength > length then
		error("clientCost.label: truncated")
	end

	local label: string = buffer.readstring(packet, cursor, labelLength)
	cursor += labelLength

	if cursor + lineLength > length then
		error("clientCost.line: truncated")
	end

	local line: string = buffer.readstring(packet, cursor, lineLength)
	cursor += lineLength

	return runtime:deliver(6, player, cursor, sideCursor, label, bit32.btest(flags, 1), line)
end

local function readbotSpawn(player: (Player | Bot)?, packet: buffer, cursor: number, _: { any }, sideCursor: number, length: number): (number, number)
	if cursor + 3 > length then
		error("botSpawn: truncated")
	end

	local flags: number = buffer.readu8(packet, cursor)
	local count: number = buffer.readu16(packet, cursor + 1)
	local behavior: ("Idle" | "Walk" | "Sprint")? = BOTSPAWN_BEHAVIOR[bit32.extract(flags, 0, 2) + 1]

	if not behavior then
		error("botSpawn.behavior: out of range")
	end

	local radius: number?
	cursor += 3

	if bit32.btest(flags, 4) then
		if cursor + 2 > length then
			error("botSpawn.radius: truncated")
		end

		local radius_2: number = buffer.readu16(packet, cursor)

		if radius_2 < 1 or radius_2 > 8192 then
			error("botSpawn.radius: out of range")
		end

		cursor += 2
		radius = radius_2
	end

	return runtime:deliver(7, player, cursor, sideCursor, count, behavior, radius)
end

local function readbotClear(player: (Player | Bot)?, _: buffer, cursor: number, _: { any }, sideCursor: number, _: number): (number, number)
	return runtime:deliver(8, player, cursor, sideCursor)
end

local function readbotWatch(player: (Player | Bot)?, packet: buffer, cursor: number, _: { any }, sideCursor: number, length: number): (number, number)
	if cursor + 1 > length then
		error("botWatch: truncated")
	end

	local flags: number = buffer.readu8(packet, cursor)
	cursor += 1

	return runtime:deliver(9, player, cursor, sideCursor, bit32.btest(flags, 1))
end

local function readbotSplit(player: (Player | Bot)?, packet: buffer, cursor: number, _: { any }, sideCursor: number, length: number): (number, number)
	if cursor + 1 > length then
		error("botSplit: truncated")
	end

	local flags: number = buffer.readu8(packet, cursor)
	cursor += 1

	return runtime:deliver(10, player, cursor, sideCursor, bit32.btest(flags, 1))
end

local function writebotRefused(reason: string)
	local offset: number, out: buffer = beginReliable(202)
	buffer.writeu8(out, offset, 5)

	if type(reason) ~= "string" then
		refuseReliable("botRefused.reason: expected string")
	end

	if #reason < 1 or #reason > 200 then
		refuseReliable("botRefused.reason: length out of range")
	end

	buffer.writeu8(out, offset + 1, #reason - 1)
	offset += 2
	buffer.writestring(out, offset, reason)
	offset += #reason
	trimReliable(offset)
end

local function writebotStats(made: number, text: string, split: boolean)
	local offset: number, out: buffer = beginReliable(1006)
	buffer.writeu8(out, offset, 6)
	local flags: number = 0

	if type(made) ~= "number" or bit32.band(made, 65535) ~= made then
		refuseReliable("botStats.made: expected u16")
	end

	buffer.writeu16(out, offset + 2, made)

	if type(text) ~= "string" then
		refuseReliable("botStats.text: expected string")
	end

	if #text > 1000 then
		refuseReliable("botStats.text: length out of range")
	end

	buffer.writeu16(out, offset + 4, #text)

	if type(split) ~= "boolean" then
		refuseReliable("botStats.split: expected boolean")
	end

	flags += split and 1 or 0
	buffer.writeu8(out, offset + 1, flags)
	offset += 6
	buffer.writestring(out, offset, text)
	offset += #text
	trimReliable(offset)
end

local function readghostAsk(player: (Player | Bot)?, packet: buffer, cursor: number, _: { any }, sideCursor: number, length: number): (number, number)
	if cursor + 1 > length then
		error("ghostAsk: truncated")
	end

	local slotsLength: number = buffer.readu8(packet, cursor)

	if slotsLength > 16 then
		error("ghostAsk.slots: length out of range")
	end

	cursor += 1

	if cursor + 2 * slotsLength > length then
		error("ghostAsk.slots: truncated")
	end

	local slots: { number } = table.create(slotsLength) :: { number }

	for index = 1, slotsLength do
		local slotsEntry: number = buffer.readu16(packet, cursor)
		cursor += 2
		slots[index] = slotsEntry
	end

	return runtime:deliver(11, player, cursor, sideCursor, slots)
end

local function writeghosts(tick: number, time: number, label: string, ghosts: { Ghost })
	local offset: number, out: buffer = beginUnreliable(461)
	buffer.writeu8(out, offset, 7)

	if type(tick) ~= "number" or bit32.band(tick, 65535) ~= tick then
		refuseUnreliable("ghosts.tick: expected u16")
	end

	buffer.writeu16(out, offset + 1, tick)

	if type(time) ~= "number" or time ~= time then
		refuseUnreliable("ghosts.time: expected f64")
	end

	buffer.writef64(out, offset + 3, time)

	if type(label) ~= "string" then
		refuseUnreliable("ghosts.label: expected string")
	end

	if #label > 32 then
		refuseUnreliable("ghosts.label: length out of range")
	end

	buffer.writeu8(out, offset + 11, #label)

	if type(ghosts) ~= "table" then
		refuseUnreliable("ghosts.ghosts: expected table")
	end

	if #ghosts > 16 then
		refuseUnreliable("ghosts.ghosts: length out of range")
	end

	buffer.writeu8(out, offset + 12, #ghosts)
	offset += 13
	buffer.writestring(out, offset, label)
	offset += #label

	for index = 1, #ghosts do
		local ghostsEntry = ghosts[index]

		if type(ghostsEntry) ~= "table" then
			refuseUnreliable("ghosts.ghosts[]: expected table")
		end

		local slot_2 = ghostsEntry.slot

		if type(slot_2) ~= "number" or bit32.band(slot_2, 65535) ~= slot_2 then
			refuseUnreliable("ghosts.ghosts[].slot: expected u16")
		end

		buffer.writeu16(out, offset, slot_2)
		local x = ghostsEntry.x

		if type(x) ~= "number" or x ~= x then
			refuseUnreliable("ghosts.ghosts[].x: expected f32")
		end

		buffer.writef32(out, offset + 2, x)
		local y = ghostsEntry.y

		if type(y) ~= "number" or y ~= y then
			refuseUnreliable("ghosts.ghosts[].y: expected f32")
		end

		buffer.writef32(out, offset + 6, y)
		local z = ghostsEntry.z

		if type(z) ~= "number" or z ~= z then
			refuseUnreliable("ghosts.ghosts[].z: expected f32")
		end

		buffer.writef32(out, offset + 10, z)
		local vx = ghostsEntry.vx

		if type(vx) ~= "number" or vx ~= vx then
			refuseUnreliable("ghosts.ghosts[].vx: expected f32")
		end

		buffer.writef32(out, offset + 14, vx)
		local vy = ghostsEntry.vy

		if type(vy) ~= "number" or vy ~= vy then
			refuseUnreliable("ghosts.ghosts[].vy: expected f32")
		end

		buffer.writef32(out, offset + 18, vy)
		local vz = ghostsEntry.vz

		if type(vz) ~= "number" or vz ~= vz then
			refuseUnreliable("ghosts.ghosts[].vz: expected f32")
		end

		buffer.writef32(out, offset + 22, vz)
		offset += 26
	end

	trimUnreliable(offset)
	markUnreliable()
end

local function readrevealDrawn(player: (Player | Bot)?, packet: buffer, cursor: number, _: { any }, sideCursor: number, length: number): (number, number)
	if cursor + 49 > length then
		error("revealDrawn: truncated")
	end

	local flags: number = buffer.readu8(packet, cursor)
	local window: number = buffer.readu16(packet, cursor + 1)
	local kind: ("Drawn" | "Undrawn" | "Steady")? = REVEALDRAWN_KIND[bit32.extract(flags, 0, 2) + 1]

	if not kind then
		error("revealDrawn.kind: out of range")
	end

	local slot_2: number = buffer.readu16(packet, cursor + 3)
	local sent: number = buffer.readf64(packet, cursor + 5)

	if sent ~= sent then
		error("revealDrawn.sent: out of range")
	end

	local arrived: number = buffer.readf64(packet, cursor + 13)

	if arrived ~= arrived then
		error("revealDrawn.arrived: out of range")
	end

	local drawn: number = buffer.readf64(packet, cursor + 21)

	if drawn ~= drawn then
		error("revealDrawn.drawn: out of range")
	end

	local waited: number = buffer.readf32(packet, cursor + 29)

	if waited ~= waited then
		error("revealDrawn.waited: out of range")
	end

	local render: number = buffer.readf64(packet, cursor + 33)

	if render ~= render then
		error("revealDrawn.render: out of range")
	end

	local x: number = buffer.readf32(packet, cursor + 41)

	if x ~= x then
		error("revealDrawn.x: out of range")
	end

	local z: number = buffer.readf32(packet, cursor + 45)

	if z ~= z then
		error("revealDrawn.z: out of range")
	end

	cursor += 49

	return runtime:deliver(12, player, cursor, sideCursor, window, kind, slot_2, sent, arrived, drawn, waited, render, x, z)
end

runtime = Volt.start({
	version = "0.1.0",
	hash = 0xA4246AB0,
	scope = "Dev",
	side = "server",
	idBytes = 1,
	options = {
		flush = 1,
		manualReplication = false,
		maxOutgoing = 262144,
		maxPacket = 8192,
		maxPacketsPerSecond = 240,
		unreliableBudget = 900,
		writeValidation = true,
	},

	messages = {
		[1] = { name = "press", kind = "event", mode = "SingleSync", queue = 64, rate = 120, read = readpress },
		[2] = { name = "corrected", kind = "event", mode = "SingleSync", queue = 64, rate = 120, read = readcorrected },
		[3] = { name = "shot", kind = "event", mode = "SingleSync", queue = 64, rate = 120, read = readshot },
		[4] = { name = "played", kind = "event", mode = "SingleSync", queue = 64, rate = 120, read = readplayed },
		[5] = { name = "run", kind = "event", mode = "SingleSync", queue = 64, rate = 120, read = readrun },
		[6] = { name = "clientCost", kind = "event", mode = "SingleSync", queue = 64, rate = 120, read = readclientCost },
		[7] = { name = "botSpawn", kind = "event", mode = "SingleSync", queue = 64, rate = 120, read = readbotSpawn },
		[8] = { name = "botClear", kind = "event", mode = "SingleSync", queue = 64, rate = 120, read = readbotClear },
		[9] = { name = "botWatch", kind = "event", mode = "SingleSync", queue = 64, rate = 120, read = readbotWatch },
		[10] = { name = "botSplit", kind = "event", mode = "SingleSync", queue = 64, rate = 120, read = readbotSplit },
		[11] = { name = "ghostAsk", kind = "event", mode = "SingleSync", queue = 64, rate = 120, read = readghostAsk },
		[12] = { name = "revealDrawn", kind = "event", mode = "SingleSync", queue = 64, rate = 120, read = readrevealDrawn },
	},

	outgoing = {
		[1] = { name = "shoot", kind = "event", reliable = true, minBytes = 2, maxBytes = 2 },
		[2] = { name = "report", kind = "event", reliable = true, minBytes = 8, maxBytes = 87 },
		[3] = { name = "clip", kind = "event", reliable = true, minBytes = 6, maxBytes = 4102 },
		[4] = { name = "runReport", kind = "event", reliable = true, minBytes = 4, maxBytes = 4004 },
		[5] = { name = "botRefused", kind = "event", reliable = true, minBytes = 3, maxBytes = 202 },
		[6] = { name = "botStats", kind = "event", reliable = true, minBytes = 6, maxBytes = 1006 },
		[7] = { name = "ghosts", kind = "event", reliable = false, minBytes = 13, maxBytes = 461 },
	},
})

beginReliable = runtime.reliable.begin
trimReliable = runtime.reliable.trim
refuseReliable = runtime.reliable.refuse
beginUnreliable = runtime.unreliable.begin
trimUnreliable = runtime.unreliable.trim
refuseUnreliable = runtime.unreliable.refuse
markUnreliable = runtime.unreliable.mark

local before: { [number]: Volt.Hook } = runtime.before

local Network = {
	press = table.freeze({
		on = function (listener: (player: Player | Bot, platform: number) -> ()): () -> ()
			return runtime:on(1, listener)
		end,

		iter = function (): () -> (number, Player | Bot, number)
			return runtime:iter(1)
		end,
	}) :: ServerListener<(number)>,

	corrected = table.freeze({
		on = function (listener: (player: Player | Bot, size: number, flagged: boolean) -> ()): () -> ()
			return runtime:on(2, listener)
		end,

		iter = function (): () -> (number, Player | Bot, number, boolean)
			return runtime:iter(2)
		end,
	}) :: ServerListener<(number, boolean)>,

	shot = table.freeze({
		on = function (listener: (player: Player | Bot, sequence: number, target: number?) -> ()): () -> ()
			return runtime:on(3, listener)
		end,

		iter = function (): () -> (number, Player | Bot, number, number?)
			return runtime:iter(3)
		end,
	}) :: ServerListener<(number, number?)>,

	shoot = table.freeze({
		fire = function (player: Player | Bot, slot_2: number)
			if (before[1] == nil or before[1](player, slot_2)) and runtime:target(player) then
				writeshoot(slot_2)
			end
		end,

		fireAll = function (slot_2: number)
			runtime:broadcast(1, nil, nil, writeshoot, slot_2)
		end,

		fireList = function (players: { Player | Bot }, slot_2: number)
			runtime:broadcast(1, players, nil, writeshoot, slot_2)
		end,

		fireExcept = function (player: Player | Bot, slot_2: number)
			runtime:broadcast(1, nil, player, writeshoot, slot_2)
		end,

		fireSet = function (players: { [Player | Bot]: true }, slot_2: number)
			runtime:broadcast(1, players, nil, writeshoot, slot_2)
		end,
	}) :: ServerEvent<(number)>,

	report = table.freeze({
		fire = function (player: Player | Bot, kind: string, detail: string, dropped: number)
			if (before[2] == nil or before[2](player, kind, detail, dropped)) and runtime:target(player) then
				writereport(kind, detail, dropped)
			end
		end,

		fireAll = function (kind: string, detail: string, dropped: number)
			runtime:broadcast(2, nil, nil, writereport, kind, detail, dropped)
		end,

		fireList = function (players: { Player | Bot }, kind: string, detail: string, dropped: number)
			runtime:broadcast(2, players, nil, writereport, kind, detail, dropped)
		end,

		fireExcept = function (player: Player | Bot, kind: string, detail: string, dropped: number)
			runtime:broadcast(2, nil, player, writereport, kind, detail, dropped)
		end,

		fireSet = function (players: { [Player | Bot]: true }, kind: string, detail: string, dropped: number)
			runtime:broadcast(2, players, nil, writereport, kind, detail, dropped)
		end,
	}) :: ServerEvent<(string, string, number)>,

	clip = table.freeze({
		fire = function (player: Player | Bot, withheld: boolean, index: number, total: number, bytes: buffer)
			if (before[3] == nil or before[3](player, withheld, index, total, bytes)) and runtime:target(player) then
				writeclip(withheld, index, total, bytes)
			end
		end,

		fireAll = function (withheld: boolean, index: number, total: number, bytes: buffer)
			runtime:broadcast(3, nil, nil, writeclip, withheld, index, total, bytes)
		end,

		fireList = function (players: { Player | Bot }, withheld: boolean, index: number, total: number, bytes: buffer)
			runtime:broadcast(3, players, nil, writeclip, withheld, index, total, bytes)
		end,

		fireExcept = function (player: Player | Bot, withheld: boolean, index: number, total: number, bytes: buffer)
			runtime:broadcast(3, nil, player, writeclip, withheld, index, total, bytes)
		end,

		fireSet = function (players: { [Player | Bot]: true }, withheld: boolean, index: number, total: number, bytes: buffer)
			runtime:broadcast(3, players, nil, writeclip, withheld, index, total, bytes)
		end,
	}) :: ServerEvent<(boolean, number, number, buffer)>,

	played = table.freeze({
		on = function (listener: (player: Player | Bot, time: number, stopped: boolean) -> ()): () -> ()
			return runtime:on(4, listener)
		end,

		iter = function (): () -> (number, Player | Bot, number, boolean)
			return runtime:iter(4)
		end,
	}) :: ServerListener<(number, boolean)>,

	run = table.freeze({
		on = function (listener: (player: Player | Bot, name: string) -> ()): () -> ()
			return runtime:on(5, listener)
		end,

		iter = function (): () -> (number, Player | Bot, string)
			return runtime:iter(5)
		end,
	}) :: ServerListener<(string)>,

	runReport = table.freeze({
		fire = function (player: Player | Bot, state: "Refused" | "Running" | "Piece" | "Passed" | "Failed" | "Queue" | "Kept" | "Report", text: string)
			if (before[4] == nil or before[4](player, state, text)) and runtime:target(player) then
				writerunReport(state, text)
			end
		end,

		fireAll = function (state: "Refused" | "Running" | "Piece" | "Passed" | "Failed" | "Queue" | "Kept" | "Report", text: string)
			runtime:broadcast(4, nil, nil, writerunReport, state, text)
		end,

		fireList = function (players: { Player | Bot }, state: "Refused" | "Running" | "Piece" | "Passed" | "Failed" | "Queue" | "Kept" | "Report", text: string)
			runtime:broadcast(4, players, nil, writerunReport, state, text)
		end,

		fireExcept = function (player: Player | Bot, state: "Refused" | "Running" | "Piece" | "Passed" | "Failed" | "Queue" | "Kept" | "Report", text: string)
			runtime:broadcast(4, nil, player, writerunReport, state, text)
		end,

		fireSet = function (players: { [Player | Bot]: true }, state: "Refused" | "Running" | "Piece" | "Passed" | "Failed" | "Queue" | "Kept" | "Report", text: string)
			runtime:broadcast(4, players, nil, writerunReport, state, text)
		end,
	}) :: ServerEvent<("Refused" | "Running" | "Piece" | "Passed" | "Failed" | "Queue" | "Kept" | "Report", string)>,

	clientCost = table.freeze({
		on = function (listener: (player: Player | Bot, label: string, measured: boolean, line: string) -> ()): () -> ()
			return runtime:on(6, listener)
		end,

		iter = function (): () -> (number, Player | Bot, string, boolean, string)
			return runtime:iter(6)
		end,
	}) :: ServerListener<(string, boolean, string)>,

	botSpawn = table.freeze({
		on = function (listener: (player: Player | Bot, count: number, behavior: "Idle" | "Walk" | "Sprint", radius: number?) -> ()): () -> ()
			return runtime:on(7, listener)
		end,

		iter = function (): () -> (number, Player | Bot, number, "Idle" | "Walk" | "Sprint", number?)
			return runtime:iter(7)
		end,
	}) :: ServerListener<(number, "Idle" | "Walk" | "Sprint", number?)>,

	botClear = table.freeze({
		on = function (listener: (player: Player | Bot) -> ()): () -> ()
			return runtime:on(8, listener)
		end,

		iter = function (): () -> (number, Player | Bot)
			return runtime:iter(8)
		end,
	}) :: ServerListener<()>,

	botWatch = table.freeze({
		on = function (listener: (player: Player | Bot, shown: boolean) -> ()): () -> ()
			return runtime:on(9, listener)
		end,

		iter = function (): () -> (number, Player | Bot, boolean)
			return runtime:iter(9)
		end,
	}) :: ServerListener<(boolean)>,

	botSplit = table.freeze({
		on = function (listener: (player: Player | Bot, on: boolean) -> ()): () -> ()
			return runtime:on(10, listener)
		end,

		iter = function (): () -> (number, Player | Bot, boolean)
			return runtime:iter(10)
		end,
	}) :: ServerListener<(boolean)>,

	botRefused = table.freeze({
		fire = function (player: Player | Bot, reason: string)
			if (before[5] == nil or before[5](player, reason)) and runtime:target(player) then
				writebotRefused(reason)
			end
		end,

		fireAll = function (reason: string)
			runtime:broadcast(5, nil, nil, writebotRefused, reason)
		end,

		fireList = function (players: { Player | Bot }, reason: string)
			runtime:broadcast(5, players, nil, writebotRefused, reason)
		end,

		fireExcept = function (player: Player | Bot, reason: string)
			runtime:broadcast(5, nil, player, writebotRefused, reason)
		end,

		fireSet = function (players: { [Player | Bot]: true }, reason: string)
			runtime:broadcast(5, players, nil, writebotRefused, reason)
		end,
	}) :: ServerEvent<(string)>,

	botStats = table.freeze({
		fire = function (player: Player | Bot, made: number, text: string, split: boolean)
			if (before[6] == nil or before[6](player, made, text, split)) and runtime:target(player) then
				writebotStats(made, text, split)
			end
		end,

		fireAll = function (made: number, text: string, split: boolean)
			runtime:broadcast(6, nil, nil, writebotStats, made, text, split)
		end,

		fireList = function (players: { Player | Bot }, made: number, text: string, split: boolean)
			runtime:broadcast(6, players, nil, writebotStats, made, text, split)
		end,

		fireExcept = function (player: Player | Bot, made: number, text: string, split: boolean)
			runtime:broadcast(6, nil, player, writebotStats, made, text, split)
		end,

		fireSet = function (players: { [Player | Bot]: true }, made: number, text: string, split: boolean)
			runtime:broadcast(6, players, nil, writebotStats, made, text, split)
		end,
	}) :: ServerEvent<(number, string, boolean)>,

	ghostAsk = table.freeze({
		on = function (listener: (player: Player | Bot, slots: { number }) -> ()): () -> ()
			return runtime:on(11, listener)
		end,

		iter = function (): () -> (number, Player | Bot, { number })
			return runtime:iter(11)
		end,
	}) :: ServerListener<({ number })>,

	ghosts = table.freeze({
		fire = function (player: Player | Bot, tick: number, time: number, label: string, ghosts: { Ghost })
			if (before[7] == nil or before[7](player, tick, time, label, ghosts)) and runtime:target(player) then
				writeghosts(tick, time, label, ghosts)
			end
		end,

		fireAll = function (tick: number, time: number, label: string, ghosts: { Ghost })
			runtime:broadcast(7, nil, nil, writeghosts, tick, time, label, ghosts)
		end,

		fireList = function (players: { Player | Bot }, tick: number, time: number, label: string, ghosts: { Ghost })
			runtime:broadcast(7, players, nil, writeghosts, tick, time, label, ghosts)
		end,

		fireExcept = function (player: Player | Bot, tick: number, time: number, label: string, ghosts: { Ghost })
			runtime:broadcast(7, nil, player, writeghosts, tick, time, label, ghosts)
		end,

		fireSet = function (players: { [Player | Bot]: true }, tick: number, time: number, label: string, ghosts: { Ghost })
			runtime:broadcast(7, players, nil, writeghosts, tick, time, label, ghosts)
		end,
	}) :: ServerEvent<(number, number, string, { Ghost })>,

	revealDrawn = table.freeze({
		on = function (listener: (player: Player | Bot, window: number, kind: "Drawn" | "Undrawn" | "Steady", slot_2: number, sent: number, arrived: number, drawn: number, waited: number, render: number, x: number, z: number) -> ()): () -> ()
			return runtime:on(12, listener)
		end,

		iter = function (): () -> (number, Player | Bot, number, "Drawn" | "Undrawn" | "Steady", number, number, number, number, number, number, number, number)
			return runtime:iter(12)
		end,
	}) :: ServerListener<(number, "Drawn" | "Undrawn" | "Steady", number, number, number, number, number, number, number, number)>,

	version = "0.1.0",

	hooks = table.freeze({
		beforeSend = runtime.beforeSend,
		afterReceive = runtime.afterReceive,
	}),

	rate = runtime.rate,

	flush = function ()
		runtime:flush()
	end,

	onFailure = function (handler: Volt.Failure): Volt.Failure
		return runtime:onFailure(handler)
	end,

	stats = function (player: (Player | Bot)?): Volt.Stats
		return runtime:stats(player)
	end,

	onJoin = function (callback: (player: Player | Bot) -> ()): () -> ()
		return runtime:onJoin(callback)
	end,

	onLeave = function (callback: (player: Player | Bot) -> ()): () -> ()
		return runtime:onLeave(callback)
	end,

	onHandshake = function (callback: (player: Player | Bot) -> ()): () -> ()
		return runtime:onHandshake(callback)
	end,

	traffic = function (player: Player | Bot): (number, number)
		return runtime:traffic(player)
	end,

	budget = function (bytesPerSecond: number?)
		runtime:budget(bytesPerSecond)
	end,

	isBot = runtime.isBot,
}

Network.events = table.freeze({
	["press"] = Network.press,
	["corrected"] = Network.corrected,
	["shot"] = Network.shot,
	["shoot"] = Network.shoot,
	["report"] = Network.report,
	["clip"] = Network.clip,
	["played"] = Network.played,
	["run"] = Network.run,
	["runReport"] = Network.runReport,
	["clientCost"] = Network.clientCost,
	["botSpawn"] = Network.botSpawn,
	["botClear"] = Network.botClear,
	["botWatch"] = Network.botWatch,
	["botSplit"] = Network.botSplit,
	["botRefused"] = Network.botRefused,
	["botStats"] = Network.botStats,
	["ghostAsk"] = Network.ghostAsk,
	["ghosts"] = Network.ghosts,
	["revealDrawn"] = Network.revealDrawn,
}) :: { [string]: any }

Network.functions = table.freeze({}) :: { [string]: any }
Network.exports = table.freeze({}) :: { [string]: any }

return table.freeze(Network)
