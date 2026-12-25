--[[
    The stand-in engine's actors and signals: clones whose messages wait for
    the next frame, signals with a serial and a parallel side, and the
    connections a destroyed clone made dropping with it
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out implementMethod

-- One message a clone was sent: the clone, its place among those started, its index, the topic, what it carried and
-- the clock as it went
export type Sent = {
	actor: any,
	clone: number,
	worker: number,
	topic: string,
	args: { n: number, [number]: any },
	at: number,
}

export type Connection = { callback: (...any) -> (), parallel: boolean, owner: any, live: boolean }
export type Signal = { [string]: any }

-- What one engine keeps: its clock, the clone whose script or callback runs now, nil for the main thread, the
-- messages sent and those not yet taken, and each started clone with its index and bound topics
export type World = {
	now: number,
	running: any,
	pending: { Sent },
	sends: { Sent },
	clones: { { actor: any, worker: number } },
	handlers: { [any]: { [string]: (...any) -> () } },
}

-- Each started clone's engine, and each Workspace's attribute signals, kept for the run
local Worlds: { [any]: World } = {}
local Changed: { [any]: { [string]: Signal } } = {}

local Actors = {}

-- A fresh engine's record, its clock at 0
function Actors.world(): World
	return { now = 0, running = nil, pending = {}, sends = {}, clones = {}, handlers = {} }
end

-- A signal with a serial and a parallel side, each connection owned by whatever ran as it was made
function Actors.signal(world: World?): Signal
	local connections: { Connection } = {}

	local function connect(callback: (...any) -> (), parallel: boolean): any
		local owner: any = world and world.running
		local made: Connection = { callback = callback, parallel = parallel, owner = owner, live = true }
		table.insert(connections, made)

		return {
			Disconnect = function (_: any)
				made.live = false
			end,
		}
	end

	return {
		connections = connections,

		Connect = function (_: any, callback: (...any) -> ()): any
			return connect(callback, false)
		end,

		ConnectParallel = function (_: any, callback: (...any) -> ()): any
			return connect(callback, true)
		end,
	}
end

-- Whether a connection holds: not disconnected, and made by the main thread or by a clone still standing
local function holds(connection: Connection): boolean
	return connection.live and (connection.owner == nil or connection.owner.Parent ~= nil)
end

-- Fires a signal's serial connections, then its parallel ones, each run as its owner
function Actors.fire(world: World?, fired: Signal, ...: any)
	for _, parallel: boolean in { false, true } do
		for _, connection: Connection in table.clone(fired.connections) do
			if connection.parallel == parallel and holds(connection) then
				if world then
					world.running = connection.owner
				end

				connection.callback(...)

				if world then
					world.running = nil
				end
			end
		end
	end
end

-- The connections that still hold across the signals given
function Actors.connected(signals: { [string]: Signal }): number
	local count: number = 0
	for _, held: Signal in signals do
		for _, connection: Connection in held.connections do
			if holds(connection) then
				count += 1
			end
		end
	end

	return count
end

-- Lune's Actor takes no messages, so a started clone's go to its engine, which a frame hands them on from
roblox.implementMethod("Actor", "SendMessage", function (actor: any, topic: string, ...: any)
	local world: World? = Worlds[actor]
	if world == nil then
		return -- A clone whose script never started has bound nothing, so it takes nothing
	end

	local clone: number, worker: number = 0, 0
	for position: number, started: { actor: any, worker: number } in world.clones do
		if started.actor == actor then
			clone, worker = position, started.worker
		end
	end

	local sent: Sent =
		{ actor = actor, clone = clone, worker = worker, topic = topic, args = table.pack(...), at = world.now }
	table.insert(world.sends, sent)
	table.insert(world.pending, sent)
end)

roblox.implementMethod("Actor", "BindToMessage", function (actor: any, topic: string, callback: (...any) -> ())
	Worlds[actor].handlers[actor][topic] = callback
end)

roblox.implementMethod("LocalScript", "GetActor", function (script: any): any
	return script.Parent
end)

-- Lune's Workspace has no attribute signals, so each name answers one of its own, fired by an engine's open
roblox.implementMethod("Workspace", "GetAttributeChangedSignal", function (workspace: any, name: string): Signal
	local signals: { [string]: Signal } = Changed[workspace] or {}
	Changed[workspace] = signals

	local found: Signal = signals[name] or Actors.signal(nil)
	signals[name] = found

	return found
end)

--[[
    Starts every Actor in the folder whose script hasn't run, as a frame
    starts one parented since: a clone carrying its index under that
    attribute is counted among those started, and run gives its script
--]]

function Actors.start(world: World, folder: any, attribute: string, run: (actor: any) -> ())
	for _, actor: any in folder:GetChildren() do
		if not actor:IsA("Actor") or Worlds[actor] then
			continue
		end

		Worlds[actor] = world
		world.handlers[actor] = {}

		local worker: unknown = actor:GetAttribute(attribute)
		if type(worker) == "number" then
			table.insert(world.clones, { actor = actor, worker = worker })
		end

		world.running = actor
		run(actor)
		world.running = nil
	end
end

--[[
    Hands on the messages sent before this frame, each to a clone still
    standing that bound its topic, unless the silent table gives its worker
    that topic
--]]

function Actors.deliver(world: World, silent: { [number]: { [string]: boolean } }?)
	local taken: { Sent } = world.pending
	world.pending = {}

	for _, sent: Sent in taken do
		local dropped: { [string]: boolean }? = silent and silent[sent.worker]
		local callback: ((...any) -> ())? = world.handlers[sent.actor][sent.topic]

		if sent.actor.Parent ~= nil and not (dropped and dropped[sent.topic]) and callback then
			world.running = sent.actor
			callback(table.unpack(sent.args, 1, sent.args.n))
			world.running = nil
		end
	end
end

-- Each clone's topics in the order it was sent them, clone by clone as each started
function Actors.asked(world: World): string
	local parts: { string } = {}
	for position: number, started: { actor: any, worker: number } in world.clones do
		local topics: { string } = {}
		for _, sent: Sent in world.sends do
			if sent.clone == position then
				table.insert(topics, sent.topic)
			end
		end

		table.insert(parts, `{started.worker}: {table.concat(topics, " ")}`)
	end

	return table.concat(parts, " | ")
end

return Actors
