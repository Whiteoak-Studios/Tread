--[[
    The recording taps moderator clips are made from: each relay tick's frame
    for the sinks observing a viewer, every command stepped and every change
    to the reliable state for their callbacks, and that state's snapshot
--]]

--!strict
--!native
local Taps = {
	-- Whether a sink observes any viewer's blocks or withheld records, which the relay and the relay stage read
	-- before each of their taps, so nothing more runs while none does
	observing = false,
	commanding = false, -- Whether onCommand has a callback, which the simulate stage reads before its tap
	reliable = false, -- Whether onReliable has one, which each change reads before its tap
}

local Changes = require(script.Changes)
local Command = require(script.Parent.Parent.Codec.Command)
local Constants = require(script.Parent.Parent.Constants)
local Fields = require(script.Parent.Parent.Codec.Fields)
local Frames = require(script.Frames)
local Merge = require(script.Parent.Parent.Functions.Merge)
local State = require(script.Parent.Parent.Step.State)
local Store = require(script.Store)
local TapTypes = require(script.Parent.Config.Types.Taps)
local Types = require(script.Parent.Parent.Types)

local MAX_COMMANDS: number = Constants.MAX_COMMANDS -- The looks a frame keeps, a Move's worth, as the feed keeps
local BODY_START: number = 1024 -- The bytes a viewer's frame body starts with, doubled whenever a block passes them

type Command = State.Command
type Key = TapTypes.Key
type Limits = Command.Limits
type Listener<T> = Store.Listener<T>
type Observer = Store.Observer
type Sink = Types.Sink

export type Stepped = TapTypes.Stepped
export type Changed = TapTypes.Changed
export type Settings = TapTypes.Settings

local Observers: { [Key]: Observer } = Store.observers
local Withholders: { [Key]: Observer } = Store.withholders

-- A copy of a list with one value taken out
local function without<T>(list: { T }, value: T): { T }
	local kept: { T } = table.clone(list)
	local index: number? = table.find(kept, value)
	if index then
		table.remove(kept, index)
	end

	return kept
end

--[[
    The member named's refusal of a viewer that is neither a Player nor one
    of Volt's bots, built only then, or nil. The member raises it at level 2
    itself, which names the line that called it
--]]

local function viewerRefusal(viewer: Key, member: string): string?
	if typeof(viewer) == "Instance" then
		if not viewer:IsA("Player") then
			return `{member} takes a Player or one of Volt's bots, not the {viewer.ClassName} {viewer:GetFullName()}`
		end
	elseif type(viewer) ~= "table" or type(viewer.Name) ~= "string" then
		return `{member} takes a Player or one of Volt's bots, not a {typeof(viewer)}`
	end

	return nil
end

-- The member named's refusal of a callback that is no function, built only then, or nil
local function functionRefusal(callback: any, member: string): string?
	if type(callback) ~= "function" then
		return `{member} takes a function, not a {typeof(callback)}`
	end

	return nil
end

-- Whether any sink observes anything, kept on Taps for the relay to read
local function settle()
	Taps.observing = next(Observers) ~= nil or next(Withholders) ~= nil
end

--[[
    Starts the taps with the game's compiled declarations, anti-ESP's
    reason for a pair and the relay's look and held item for a slot. It
    runs once
--]]

function Taps.start(settings: Settings)
	if Store.running then
		error("Taps.start runs once, and it has already run", 2)
	elseif type(settings.reason) ~= "function" or type(settings.wearing) ~= "function" then
		error("Taps.start takes reason and wearing as functions", 2)
	end

	Store.running = {
		hash = Fields.hash(settings.layout),
		reason = settings.reason,
		wearing = settings.wearing,
	}
end

--[[
    Connects a sink its member has checked to one of the two observer maps,
    made for the viewer at its first sink, and gives back the closure that
    disconnects it, which drops the viewer once its last sink goes
--]]

local function connect(map: { [Key]: Observer }, key: Key, sink: Sink): () -> ()
	local kept: Observer? = map[key]
	local listening: Observer
	if kept then
		listening = kept
	else
		-- A table for each look a frame keeps, so stepping a command makes none
		local looks: { Command } = {}
		for index: number = 1, MAX_COMMANDS do
			looks[index] = Command.new()
		end

		listening = {
			sinks = {} :: { Listener<Sink> },
			body = buffer.create(BODY_START),
			filled = 0,
			blocks = 0,
			owner = nil :: buffer?,
			ownerLength = 0,
			ownerId = 0,
			lag = 0,
			limits = nil :: Limits?,
			looks = looks,
			count = 0,
		}
		map[key] = listening
	end

	local listener: Listener<Sink> = { callback = sink, connected = true }
	local sinks: { Listener<Sink> } = table.clone(listening.sinks)
	table.insert(sinks, listener)
	listening.sinks = sinks
	settle()

	return function ()
		if not listener.connected then
			return
		end

		listener.connected = false
		listening.sinks = without(listening.sinks, listener)

		if #listening.sinks == 0 and map[key] == listening then
			map[key] = nil
			settle()
		end
	end
end

--[[
    Tap 1: calls a sink once every relay tick, after relevancy, the bands,
    the allocator and anti-ESP, with each block the relay sent the viewer
    that tick, a moderator's copies of its target's included, each record's
    send reason beside it, and the viewer's OwnerState while it owns a
    character, with its view lag and the looks it stepped since the last
    frame. A viewer sent nothing gets a frame with no blocks
--]]

function Taps.observe(viewer: Key, sink: Sink): () -> ()
	Store.setup("server:observe")
	local refusal: string? = viewerRefusal(viewer, "server:observe") or functionRefusal(sink, "server:observe")
	if refusal then
		error(refusal, 2)
	end

	return connect(Observers, viewer, sink)
end

--[[
    Tap 5: calls a sink once every relay tick with the withheld blocks of a
    viewer a moderator spectates, the culled players anti-ESP held back from
    it, never an Invisible or Parked one, with their look entries and each
    record's reason, and a frame with no blocks while no one spectates it
--]]

function Taps.observeWithheld(viewer: Key, sink: Sink): () -> ()
	Store.setup("server:observeWithheld")
	local refusal: string? = viewerRefusal(viewer, "server:observeWithheld")
		or functionRefusal(sink, "server:observeWithheld")
	if refusal then
		error(refusal, 2)
	end

	return connect(Withholders, viewer, sink)
end

--[[
    Taps 2 and 3: calls back with every command a character steps, a
    stand-in included, the base look at full precision, and the state the
    step produced. The command and the state are valid during the call
--]]

function Taps.onCommand(callback: Stepped): () -> ()
	Store.setup("server:onCommand")
	local refusal: string? = functionRefusal(callback, "server:onCommand")
	if refusal then
		error(refusal, 2)
	end

	local listener: Listener<Stepped> = { callback = callback, connected = true }
	local listeners: { Listener<Stepped> } = table.clone(Store.commandListeners)
	table.insert(listeners, listener)
	Store.commandListeners = listeners
	Taps.commanding = true

	return function ()
		if listener.connected then
			listener.connected = false
			Store.commandListeners = without(Store.commandListeners, listener)
			Taps.commanding = #Store.commandListeners > 0
		end
	end
end

--[[
    Tap 4: calls back with every change to the state a snapshot holds, a
    slot's entry, its look, its held item or a death, with the value before
    it, so a recorder walks back from a snapshot to its ring's start
--]]

function Taps.onReliable(callback: Changed): () -> ()
	Store.setup("server:onReliable")
	local refusal: string? = functionRefusal(callback, "server:onReliable")
	if refusal then
		error(refusal, 2)
	end

	local listener: Listener<Changed> = { callback = callback, connected = true }
	local listeners: { Listener<Changed> } = table.clone(Store.reliableListeners)
	table.insert(listeners, listener)
	Store.reliableListeners = listeners
	Taps.reliable = true

	return function ()
		if listener.connected then
			listener.connected = false
			Store.reliableListeners = without(Store.reliableListeners, listener)
			Taps.reliable = #Store.reliableListeners > 0
		end
	end
end

-- Takes a viewer out of one observer map, each of its sinks disconnected
local function forget(map: { [Key]: Observer }, key: Key)
	local observer: Observer? = map[key]
	if not observer then
		return
	end

	for _, listener: Listener<Sink> in observer.sinks do
		listener.connected = false
	end

	map[key] = nil
end

--[[
    Forgets a viewer that left: no sink of its is called again, and one
    its game disconnects later does nothing
--]]

function Taps.leave(key: Key)
	forget(Observers, key)
	forget(Withholders, key)
	settle()
end

-- Every function a part lists is defined with its signature, and every function a file defines is listed
local _: TapTypes.Own, _: TapTypes.Frames, _: TapTypes.Changes = Taps, Frames, Changes
local _: typeof(Taps), _: typeof(Frames), _: typeof(Changes) =
	Taps :: TapTypes.Own, Frames :: TapTypes.Frames, Changes :: TapTypes.Changes

-- Each sibling's functions join the module's table, and a name defined twice stops the load
Merge(Taps, { Frames, Changes }, "Taps")

return Taps :: TapTypes.Taps
