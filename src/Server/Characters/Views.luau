--[[
    Who is sent what of a character beyond the relay's own choice: a
    moderator's spectate and its end, the players a target is sent to, and
    a viewer sent a shooter faster after a near miss
--]]

--!strict
--!native
local CharacterTypes = require(script.Parent.Parent.Config.Types.Characters)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Guards = require(script.Parent.Guards)
local Handles = require(script.Parent.Handles)
local Record = require(script.Parent.Parent.Parent.Codec.Record)
local Relay = require(script.Parent.Parent.Relay)
local Spectate = require(script.Parent.Parent.Spectate)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Parent.Types)

local WRAP: number = Constants.U16_VALUES -- A wire tick is a u16
local MAX_WATCHERS: number = Constants.MAX_WATCHERS -- The watchers one target takes

type Key = CharacterTypes.Key
type Self = Types.Character
type Target = CharacterTypes.Target

local ByKey: { [Key]: Self } = Store.byKey
local Character = Handles.character

local Views = {}

--[[
    Starts a moderator spectating a target's character, switches it to a
    new one, or with nil ends it. The view the moderator gets starts on the
    next relay tick: a start or a switch makes every character the target
    is sent a fresh reveal on the target's own view, and an end does the
    same with the moderator's. A moderator with no character is refused, and
    so is a target's 32nd watcher, before anything changes
--]]

function Views.spectate(moderator: Key, target: Self?)
	Guards.running("server:spectate")

	local own: Self? = ByKey[moderator]
	if not own or not own._live then
		error(`server:spectate takes a moderator with a character, and {Guards.nameOf(moderator)} has none`, 2)
	end

	local tick: number = (Store.relayTick + 1) % WRAP

	if target == nil then
		if Spectate.unwatch(moderator, tick) then
			Relay.revealAll(moderator)
		end

		return
	end

	local metatable: any = getmetatable(target :: any)
	if type(target) ~= "table" or metatable ~= Character or not target._live then
		error(`server:spectate takes a live character as its target, or nil to end, not a {typeof(target)}`, 2)
	end

	local key: Key = target.player
	local watchers: { Key }? = Spectate.watchers(key)
	if watchers and #watchers >= MAX_WATCHERS and not table.find(watchers, moderator) then
		error(`{Guards.nameOf(key)} already has the {MAX_WATCHERS} watchers one target takes`, 2)
	end

	Spectate.watch(moderator, key, Record.id(target._slot, target._generation), tick)
	Relay.revealAll(key)
end

--[[
    Ends every spectate of a key and the key's own, for a death, a sleep, a
    destroy or a leave, each moderator sent the end and given its own view
    back from the next relay tick
--]]

function Views.endSpectates(key: Key)
	local watchers: { Key }? = Spectate.watchers(key)
	local ended: { Key } = {}
	if watchers then
		table.move(watchers, 1, #watchers, 1, ended)
	end

	if Spectate.targetOf(key) ~= nil then
		table.insert(ended, key)
	end

	Spectate.leave(key, (Store.relayTick + 1) % WRAP)

	for _, moderator: Key in ended do
		Relay.revealAll(moderator)
	end
end

--[[
    The players currently sent a target's current life, with the moderators
    spectating each viewer, bots among the viewers included, in a list of
    their own, none for a target ended
--]]

function Views.viewersOf(target: Target): { Player }
	Guards.running("server:viewersOf")

	local slot: number = Handles.slotOf(target, "server:viewersOf")
	local players: { Player } = {}
	if not target._live then
		return players
	end

	for _, key: Key in Relay.viewersOf(slot) do
		if typeof(key) == "Instance" then
			table.insert(players, key :: Player)
		end

		-- A moderator watching a viewer sees the target on the viewer's screen, so a cue sent there reaches it too
		for _, moderator: Player in Spectate.spectatorsOf(key) do
			table.insert(players, moderator)
		end
	end

	return players
end

--[[
    A shooter's bullet passed near a viewer, so the viewer is sent the
    shooter's character faster for a time, while it is sent it at all. A
    shooter with no character is left as it is
--]]

function Views.reportShotNear(shooter: Key, viewer: Key)
	Guards.running("server:reportShotNear")

	local character: Self? = ByKey[shooter]
	if character then
		Relay.shotNear(viewer, character._slot)
	end
end

return Views
