--[[
    A moderator's spectate: its start, switch and end, the target's feeds,
    the target drawn between its last two feed states with the eye it views
    from, and the target's rig taken out at its first feed
--]]

--!strict
local Spectate = {}

local ClientTypes = require(script.Parent.Config.Types.Client)
local Constants = require(script.Parent.Parent.Constants)
local Eye = require(script.Parent.Parent.Step.Eye)
local Feed = require(script.Parent.Parent.Codec.Feed)
local Interpolate = require(script.Parent.Interpolate)
local Math = require(script.Parent.Parent.Step.Math)
local OwnerState = require(script.Parent.Parent.Codec.OwnerState)
local Playback = require(script.Parent.Playback)
local Public = require(script.Parent.Parent.Step.Public)
local Record = require(script.Parent.Parent.Codec.Record)
local Sequence = require(script.Parent.Parent.Codec.Sequence)
local State = require(script.Parent.Parent.Step.State)

local WIRE: number = Constants.U16_VALUES -- The values a u16 wire tick holds

type Self = ClientTypes.Client
type StepState = State.State
type Values = State.Values
type Watch = ClientTypes.Watch
type World = State.World

--[[
    Takes a spectate's start, switch or end as Volt's Spectate sends it:
    the characters drawn from before the new view's first tick close, the
    old target's rig goes back to the pool, and a new target is drawn from
    its feed from then on, its world rig taking the local player's own rig
    setting on this screen
--]]

function Spectate._spectate(self: Self, target: number?, tick: number)
	if self._refused then
		return
	end

	Interpolate.restart(tick)

	local watching: Watch? = self._watching
	if watching then
		self._watching = nil
		self:_despawn(watching.slot)
	end

	if target == nil then
		return
	end

	local slot: number, generation: number = Record.split(target)
	self._watching = {
		slot = slot,
		generation = generation,
		states = 0,
		older = State.new(),
		newer = State.new(),
		spare = State.new(),
		drawn = State.new(),
		tick = 0,
		arrived = 0,
		yaw = 0,
		pitch = 0,
		headYaw = 0,
		headPitch = 0,
		rig = nil,
		died = false,
	}
end

--[[
    Takes one feed as Volt's Feed sends it while the client spectates: the
    target's OwnerState becomes the newer of the two it is drawn between,
    one no newer than that is a straggler and dropped, and the newest
    stepped command's look is the one its eye looks along
--]]

function Spectate._feed(self: Self, data: buffer)
	local watching: Watch? = self._watching
	if not watching then
		return
	end

	local feed: Feed.Feed = self._feedRead
	Feed.read(data, feed, self._limits)

	local spare: StepState = watching.spare
	OwnerState.read(feed.ownerData, feed.ownerAt, feed.ownerLength, spare, nil, self._limits)

	if watching.states > 0 and Sequence.difference(spare.tick, watching.newer.tick) <= 0 then
		return
	end

	watching.spare = watching.older
	watching.older = watching.newer
	watching.newer = spare
	watching.states = math.min(watching.states + 1, 2)
	watching.arrived = self._clock

	if feed.count > 0 then
		local look: Feed.Look = feed.looks[1]
		watching.yaw = look.yaw
		watching.pitch = look.pitch
		watching.headYaw = look.headYaw
		watching.headPitch = look.headPitch
	end
end

--[[
    The spectated target as drawn now, between its last two feed states
    over the ticks between them from the newer's arrival on, never across
    a teleport or a change of platform, with the tick it is drawn at, and
    its cleared eye and newest look made the eye the client views; nil
    before its first feed. It makes no table
--]]

function Spectate._view(self: Self): StepState?
	local watching: Watch? = self._watching
	if not watching or watching.states == 0 then
		return nil
	end

	local drawn: StepState = watching.drawn
	local older: StepState = watching.older
	local newer: StepState = watching.newer

	local t: number = 1
	if watching.states > 1 then
		local span: number = Sequence.difference(newer.tick, older.tick) / self._simulation
		t = math.clamp((self._clock - watching.arrived) / span, 0, 1)
	end

	-- The tick goes with the share the state was drawn at, the older's while it holds and the newer's from its time on
	local share: number = Playback.between(older, newer, t, drawn)
	local fromTick: number = older.tick
	watching.tick = Math.lerp(fromTick, fromTick + Sequence.difference(newer.tick, fromTick), share) % WIRE

	local world: World = self._world
	self._eye = Eye.clear(drawn, world)
	self._look =
		Public.look(watching.yaw, watching.pitch, watching.headYaw, watching.headPitch, world.settings.headCone)

	return drawn
end

--[[
    Takes the spectated target's rig out once its first feed has come,
    dressed as the look entries last gave it, and tells the pool it is the
    target's, whose world rig takes the local player's own rig setting
--]]

function Spectate._watch(self: Self, watching: Watch)
	local slot: number = watching.slot
	if not self._rigged[slot] then
		local occupant: Instance?, outfit: Values, held: Values? = Interpolate.occupant(slot)
		self:_spawn(slot, "Player", occupant :: Player?, outfit, held)
	end

	local model: Model? = self._models[slot]
	if model and model ~= watching.rig then
		watching.rig = model
		self._rigs:watch(slot)
	end
end

return Spectate
