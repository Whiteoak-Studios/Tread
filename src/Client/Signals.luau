--[[
    The client's signals a game connects: corrections, teleports, markers,
    footsteps, and every rig drawn and put away
--]]

--!strict
local Signals = {}

local Block = require(script.Parent.Parent.Codec.Block)
local Callbacks = require(script.Parent.Callbacks)
local ClientTypes = require(script.Parent.Config.Types.Client)
local Engine = require(script.Parent.Parent.Step.Engine)
local PlaybackTypes = require(script.Parent.Config.Types.Playback)
local Predict = require(script.Parent.Predict)
local Types = require(script.Parent.Parent.Types)

type Corrected = ClientTypes.Corrected
type Despawned = ClientTypes.Despawned
type Footstep = Types.Footstep
type Heard = ClientTypes.Heard
type Marker = ClientTypes.Marker
type Playback = PlaybackTypes.Playback
type Self = ClientTypes.Client
type Slot = Types.Slot
type Spawned = ClientTypes.Spawned
type Teleported = ClientTypes.Teleported

local fire: <A...>(listeners: { [{ nil }]: (A...) -> () }, A...) -> () = Callbacks.fire
local connect: <A...>(listeners: { [{ nil }]: (A...) -> () }, callback: (A...) -> (), member: string) -> () -> () =
	Callbacks.connect

-- A live footstep, dropped while a playback runs, whose clip raises its own
function Signals._footstep(self: Self, step: Block.Footstep)
	if self._playback then
		return
	end

	self:_hear(step)
end

-- Hands each footstep callback its own copy of a step, whose table its reader refills, crossed onto Vector3
function Signals._hear(self: Self, step: Block.Footstep)
	if next(self._heard) == nil then
		return
	end

	local heard: Footstep = { at = Engine.toVector3(step.at), kind = step.kind, material = step.material }
	fire(self._heard, heard)
end

--- Calls back on every replay of the owner's prediction, with the
--- correction's size in studs and whether grounded, posture, mode or the
--- ridden platform flipped.
--- @method onCorrected
--- @within Client
--- @param callback (size: number, flagged: boolean) -> ()
--- @return () -> () -- The closure that disconnects it

function Signals.onCorrected(self: Self, callback: Corrected): () -> ()
	if type(callback) ~= "function" then
		error(`client:onCorrected takes a function, not a {typeof(callback)}`, 2)
	end

	return Predict.onCorrected(callback)
end

--- Calls back once each time the local player's body lands from a
--- teleport, with the facing the teleport set, in radians as the state's
--- facing gives it, along -Z at 0 and -X at a quarter turn, so the game's
--- camera can turn to it. The commands sent before it came still carry the
--- old look, so the server's body faces that way until it runs the first
--- command sampled after the camera turned.
--- @method onTeleported
--- @within Client
--- @param callback (facing: number) -> ()
--- @return () -> () -- The closure that disconnects it

function Signals.onTeleported(self: Self, callback: Teleported): () -> ()
	return connect(self._teleported, callback, "onTeleported")
end

--- Calls back on every animation marker a drawn rig's track reaches, a
--- playback's rigs included, with its slot, the marker's name and its
--- value.
--- @method onMarker
--- @within Client
--- @param callback (slot: Slot, marker: string, value: string) -> ()
--- @return () -> () -- The closure that disconnects it

function Signals.onMarker(self: Self, callback: Marker): () -> ()
	if type(callback) ~= "function" then
		error(`client:onMarker takes a function, not a {typeof(callback)}`, 2)
	end

	return self._rigs:onMarker(function (slot: number, marker: string, value: string)
		local drawn: Slot? = self._rigged[slot]
		local playback: Playback? = self._playback
		if playback then
			drawn = playback:slotOf(slot)
		end

		if drawn then
			callback(drawn, marker, value)
		end
	end)
end

--- Calls back on each step a culled enemy the viewer can hear takes, with
--- the step's own copy: where it fell, its kind and the ground's material.
--- @method onFootstep
--- @within Client
--- @param callback (step: Footstep) -> ()
--- @return () -> () -- The closure that disconnects it

function Signals.onFootstep(self: Self, callback: Heard): () -> ()
	return connect(self._heard, callback, "onFootstep")
end

--- Calls back when a slot's rig is drawn: a character, sleeper or body
--- revealed, the owner's own body started, a spectated target's first
--- feed, or a dying rig turned into its body. While the client spectates,
--- a slot's withheld says whether anti-ESP withheld it from the target.
--- A player anti-ESP hides while its rig is drawn in Workspace leaves a
--- frozen body where it stood, and once the server shows that player
--- again the callback comes with that same rig, in the frame its first
--- pose moves it to where the player is, so what a game hangs on a spawned
--- rig never shows at the stale place. A player hidden again before that
--- pose tells nothing.
--- @method onSpawned
--- @within Client
--- @param callback (slot: Slot, rig: Model) -> ()
--- @return () -> () -- The closure that disconnects it

function Signals.onSpawned(self: Self, callback: Spawned): () -> ()
	return connect(self._spawned, callback, "onSpawned")
end

--- Calls back when a slot's rig is put away: hidden, its slot freed or
--- given a new life, dropped by a spectate's start or end, or turned into
--- its body. A player's rig that is drawn in Workspace when anti-ESP
--- hides it stays there as a frozen body, holding its pose and its held
--- item, and the callback comes at that hide all the same, so a game takes
--- off there what it hung on the slot, such as a held light. It comes
--- once: the frozen body's own end, back to the pool or spawned again as
--- the same rig, calls it no more.
--- @method onDespawned
--- @within Client
--- @param callback (slot: Slot) -> ()
--- @return () -> () -- The closure that disconnects it

function Signals.onDespawned(self: Self, callback: Despawned): () -> ()
	return connect(self._despawned, callback, "onDespawned")
end

return Signals
