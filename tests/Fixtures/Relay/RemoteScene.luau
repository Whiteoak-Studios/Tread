--[[
    The remote case's scene on both relays: the bodies and viewers made and
    changed alike on each, the seeded draws that place and hide them, and
    the per-run comparison of all the two relays sent and answer
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local RemoteSides = require("./RemoteSides")

local MODULUS: number = 2 ^ 31 - 1 -- Park and Miller's generator
local MULTIPLIER: number = 16807
local SEED: number = 505
local QUIET_SEED: number = 707 -- The quiet bits' own generator, so the runs' draws are the same with them as without
local QUIET_SHARE: number = 0.5 -- A slot's chance of its quiet bit a run, whatever its kind

-- Anti-ESP's kinds as AntiEsp.answers gives them
local PLAYER: number = RemoteSides.player
local LYING: number = RemoteSides.lying
local NPC: number = RemoteSides.npc

type Model = RemoteSides.Model
type Side = RemoteSides.Side
type Client = RemoteSides.Client
type Front = RemoteSides.Front

export type Generator = () -> number

-- The scene's draws, bodies and viewers, and the moves that change them alike on both relays
export type Scene = {
	random: Generator,
	states: { [number]: any }, -- Each body's state by its slot
	viewers: { any },
	players: { any }, -- The players a case joins, whose hidden slots each shuffle draws
	spawn: (kind: string, position: vector) -> number,
	despawn: (slot: number) -> (),
	join: (name: string, at: vector, owned: boolean, home: number?) -> any,
	leave: (viewer: any) -> (),
	observe: (viewer: any, withheld: boolean) -> (),
	shuffle: (share: number) -> (),
	quieten: () -> (),
	differs: (run: number, tick: number, extras: { any }) -> (string?, number),
}

local label: (keys: { any }, count: number?) -> string = RemoteSides.label

local RemoteScene = {}

--[[
    A seeded generator of numbers between 0 and 1
--]]

local function generator(seed: number): Generator
	local value: number = seed

	return function (): number
		value = value * MULTIPLIER % MODULUS

		return value / MODULUS
	end
end

--[[
    Whether one key's name sorts before another's
--]]

local function byName(a: any, b: any): boolean
	return (a.Name or "?") < (b.Name or "?")
end

--[[
    Why two lists of logged lines differ, or nil when they match
--]]

local function compare(what: string, serial: { string }, worker: { string }): string?
	for index: number = 1, math.max(#serial, #worker) do
		if serial[index] ~= worker[index] then
			local expected: string = string.sub(serial[index] or "nothing", 1, 80)
			local got: string = string.sub(worker[index] or "nothing", 1, 80)

			return `{what} {index} differs: serial gave "{expected}", the workers "{got}"`
		end
	end

	return nil
end

--[[
    The scene over the two relays, the front and the model, its generators
    seeded and no body or viewer in it yet
--]]

function RemoteScene.new(serial: Side, workers: Side, front: Front, model: Model, clients: { [any]: Client }): Scene
	local random: Generator = generator(SEED)
	local quietRandom: Generator = generator(QUIET_SEED)
	local states: { [number]: any } = {}
	local viewers: { any } = {}
	local players: { any } = {}
	local State: any =
		serial.globals.require(serial.globals.game:GetService("ReplicatedStorage").Packages.Tread.Step.State)

	--[[
	    A body of a kind in both relays' slot tables, resting on the ground
	--]]

	local function spawn(kind: string, position: vector): number
		local slot: number = serial.Slots.take(kind)
		if workers.Slots.take(kind) ~= slot then
			error("The two slot tables gave a body different slots")
		end

		serial.Slots.setEntry(slot, { kind = kind, rig = "A" })
		workers.Slots.setEntry(slot, { kind = kind, rig = "A" })

		local state: any = State.new()
		state.position = position
		state.mode = "Ground"
		state.grounded = true
		state.groundMaterial = roblox.Enum.Material.Grass
		states[slot] = state

		model.top = math.max(model.top, slot)
		if kind == "Player" then
			model.kinds[slot] = PLAYER
		elseif kind == "Npc" then
			model.kinds[slot] = NPC
		else
			model.kinds[slot] = LYING
		end

		return slot
	end

	--[[
	    A body gone from the states, the model and both relays' slot tables
	--]]

	local function despawn(slot: number)
		states[slot] = nil
		model.kinds[slot] = nil
		serial.Slots.release(slot)
		workers.Slots.release(slot)
	end

	--[[
	    A viewer on both sides, the same key and the same table, with a body
	    when owned and the worker it is pinned to
	--]]

	local function join(name: string, at: vector, owned: boolean, home: number?): any
		local key: any = { Name = name }
		clients[key] = { newest = 0, received = {} }
		model.hidden[key] = {}
		front.pinned[key] = home

		local viewer: any = { key = key, slot = nil, position = at, acknowledged = 0, received = 0, target = nil }
		if owned then
			viewer.slot = spawn("Player", at)
		end

		table.insert(viewers, viewer)

		return viewer
	end

	--[[
	    A viewer gone from the list and from both relays
	--]]

	local function leave(viewer: any)
		table.remove(viewers, table.find(viewers, viewer))
		serial.Relay.remove(viewer.key)
		workers.Relay.remove(viewer.key)
	end

	--[[
	    Sinks on both sides for a viewer's frames, or its withheld records'
	    with withheld
	--]]

	local function observe(viewer: any, withheld: boolean)
		local name: string = viewer.key.Name
		if withheld then
			name = `{name} withheld`
		end

		for _, relay: Side in { serial, workers } do
			relay.frames[name] = relay.frames[name] or {}

			--[[
			    Keeps a frame's bytes in the side's list for the viewer
			--]]

			local function sink(_: number, data: buffer)
				table.insert(relay.frames[name], buffer.tostring(data))
			end

			if withheld then
				relay.Taps.observeWithheld(viewer.key, sink)
			else
				relay.Taps.observe(viewer.key, sink)
			end
		end

		if not withheld then
			table.insert(front.observed, viewer.key)
		end
	end

	--[[
	    Draws afresh which other players each player has hidden, each with
	    the share's chance
	--]]

	local function shuffle(share: number)
		for _, viewer: any in players do
			for _, other: any in players do
				if other ~= viewer and other.slot ~= nil then
					model.hidden[viewer.key][other.slot] = random() < share
				end
			end
		end
	end

	--[[
	    Quiet bits on any slot, free ones', NPCs' and teammates' among them,
	    which the workers must still send as asks
	--]]

	local function quieten()
		for _, viewer: any in viewers do
			local quiet: { [number]: boolean } = {}
			for slot: number = 0, model.top do
				quiet[slot] = quietRandom() < QUIET_SHARE
			end

			model.quiet[viewer.key] = quiet
		end
	end

	--[[
	    Each side's taps finished, then why the two relays' sends, asks,
	    frames, counts, keyframes, isSent and viewersOf answers differ this
	    run, or nil, with the frames compared
	--]]

	local function differs(run: number, tick: number, extras: { any }): (string?, number)
		for _, relay: Side in { serial, workers } do
			if relay.Taps.observing then
				relay.Taps.finish(tick)
			end
		end

		local frameCount: number = 0
		local why: string? = compare(`Run {run}'s send or ask`, serial.log, workers.log)
		for name: string, frames: { string } in serial.frames do
			why = why or compare(`Run {run}'s {name} frame`, frames, workers.frames[name])
			frameCount += #frames
			table.clear(frames)
			table.clear(workers.frames[name])
		end

		-- The front's queries, answered from the copies the results keep level
		local serialCounts: { number } = { serial.Relay.counts() }
		local workerCounts: { number } = { workers.Relay.counts() }
		for at: number = 1, 4 do
			if why == nil and serialCounts[at] ~= workerCounts[at] then
				why = `Run {run}'s count {at} was {serialCounts[at]} serially and {workerCounts[at]} on the workers`
			end
		end

		local everyone: { any } = table.clone(viewers)
		for _, extra: any in extras do
			table.insert(everyone, extra)
		end

		for _, viewer: any in everyone do
			local key: any = viewer.key
			if
				why == nil
				and buffer.tostring(serial.Relay.keyframe(key)) ~= buffer.tostring(workers.Relay.keyframe(key))
			then
				why = `Run {run}'s keyframe for {key.Name} differs`
			end

			for slot: number = 0, model.top do
				if why == nil and serial.Relay.isSent(key, slot) ~= workers.Relay.isSent(key, slot) then
					why = `Run {run}'s isSent for {key.Name} and slot {slot} differs`
				end
			end
		end

		-- As a set, since a key that leaves and comes back may come back elsewhere in a relay's walk of its views
		for slot: number = 0, model.top do
			local serialKeys: { any } = serial.Relay.viewersOf(slot)
			local workersKeys: { any } = workers.Relay.viewersOf(slot)
			table.sort(serialKeys, byName)
			table.sort(workersKeys, byName)

			local serialOf: string = label(serialKeys)
			local workersOf: string = label(workersKeys)
			if why == nil and serialOf ~= workersOf then
				why = `Run {run}'s viewersOf slot {slot} was "{serialOf}" serially and "{workersOf}" on the workers`
			end
		end

		return why, frameCount
	end

	return {
		random = random,
		states = states,
		viewers = viewers,
		players = players,
		spawn = spawn,
		despawn = despawn,
		join = join,
		leave = leave,
		observe = observe,
		shuffle = shuffle,
		quieten = quieten,
		differs = differs,
	}
end

return RemoteScene
