--[[
    The server's messages about the client itself: the handshake, the
    render distance it announces, a landed teleport, and the slot table
    with the local player's own body it ends
--]]

--!strict
local Messages = {}

local Callbacks = require(script.Parent.Callbacks)
local ClientTypes = require(script.Parent.Config.Types.Client)
local Constants = require(script.Parent.Parent.Constants)
local Interpolate = require(script.Parent.Interpolate)
local Predict = require(script.Parent.Predict)
local Reliable = require(script.Parent.Parent.Codec.Reliable)
local Steps = require(script.Parent.Rigs.Steps)

local WIRE: number = Constants.U16_VALUES -- The values a u16 wire tick holds
local FARTHEST_VIEW: number = WIRE - 1 -- The farthest render distance View's u16 carries, in whole studs
local YAW_SCALE: number = Constants.YAW_SCALE -- Steps a radian of facing, as OwnerState reads it

type Self = ClientTypes.Client

local fire: <A...>(listeners: { [{ nil }]: (A...) -> () }, A...) -> () = Callbacks.fire

--[[
    Holds the server's hash of its shared table against this one's: a match
    lets the client play and starts the clock at the server's tick, and a
    mismatch stops it for good, warns with both hashes and kicks the local
    player with them, so a client with other declarations or values never
    plays

    @ tick | the server's simulation tick, unwrapped from its start
--]]

function Messages._handshake(self: Self, hash: number, tick: number)
	if self._refused then
		return
	elseif hash == self._hash then
		self._verified = true

		-- What every later u16 tick unwraps against, a step's included
		self._ticks = tick
		self._world.clock = tick
		self:_announce()

		return
	end

	self._refused = true
	self._verified = false

	local ours: string = `This client's shared settings hash to {self._hash}`
	local message: string = `{ours} and the server's to {hash}, so Tread's client can't play here`
	Callbacks.warn(message)
	self._player:Kick(message)
end

-- Tells the server the render distance, rounded up to whole studs and held to what View carries, at the next flush
function Messages._announce(self: Self)
	self._sendView(math.min(math.ceil(self._renderDistance), FARTHEST_VIEW))
end

--[[
    Takes a landed teleport's facing as Volt's Teleported sends it, in
    OwnerState's steps, and tells every teleport callback the facing in
    radians, as the local player's state gives it

    @ facing | the u16 steps of a turn the landing set the body facing
--]]

function Messages._teleport(self: Self, facing: number)
	if self._refused then
		return
	end

	-- A recording can be drawing another life in this live slot
	if self._rigs._steps and not self._playback then
		Steps.clear(self._rigs, self._own)
	end
	fire(self._teleported, facing / YAW_SCALE)
end

--[[
    Takes the slot table's entries as Volt's Slots sends them: the local
    player's own slot first, ending its body when its slot is freed, given
    to another or replaced, and a body a death drew whose slot the table
    ends, then every entry to the remote interpolation
--]]

function Messages._slots(self: Self, entries: { Reliable.Entry })
	if self._refused then
		return
	end

	for _, entry: Reliable.Entry in entries do
		local slot: number, generation: number, rig: Reliable.Rig?, player: Instance? = Reliable.read(entry)

		-- A body a death drew may have no stretch of its own the interpolation would end, so the table ends it here
		local lying: number? = self._deaths[slot]
		if lying ~= nil and (rig == nil or generation ~= lying) then
			self:_despawn(slot)
		end

		if rig ~= nil and player == self._player then
			if slot ~= self._own or generation ~= self._generation then
				self:_leave()
				self._own = slot
				self._generation = generation
			end
		elseif slot == self._own then
			self:_leave()
		end
	end

	Interpolate.slots(entries)
end

--[[
    Ends the local player's own body: its prediction goes back to waiting
    for an OwnerState, and its rig, if one is still out for its slot, goes
    back to the pool
--]]

function Messages._leave(self: Self)
	local own: number? = self._own
	if own == nil then
		return
	end

	self._own = nil
	self._outfit = nil
	self._held = nil
	Predict.reset()
	self:_despawn(own)
end

return Messages
