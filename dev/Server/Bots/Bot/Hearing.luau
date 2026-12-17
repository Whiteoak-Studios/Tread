--[[
    What a bot hears and reads: its body as the server stepped it, the wait
    from a fault's end for that body to move, its OwnerStates and their
    acknowledgments, and the relay blocks it acknowledges
--]]

--!strict
local Hearing = {}

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Root = Packages.Tread
local Block = require(Root.Codec.Block)
local Constants = require(Root.Constants)
local OwnerState = require(Root.Codec.OwnerState)
local Sequence = require(Root.Codec.Sequence)
local State = require(Root.Step.State)

local Types = require(script.Parent.Parent.Config.Types.Bot)

local ACK_MASK_BITS: number = Constants.ACK_MASK_BITS
local OWNER_ACK_BYTES: number = Constants.OWNER_ACK_BYTES -- An OwnerState acknowledged, its command, tick and depth
local MASK: number = 2 ^ ACK_MASK_BITS - 1 -- The acknowledgment mask's bits

type Bot = Types.Bot
type Measure = Types.Measure
type Recovery = Types.Recovery

-- The horizontal distance between two points
local function across(from: vector, to: vector): number
	local x: number, z: number = to.x - from.x, to.z - from.z

	return math.sqrt(x * x + z * z)
end

--[[
    Reads its body as the server stepped it this tick: a tick it was not
    crouched on a command of the bot's own that held crouch, and the end of
    a wait for it to move across the ground on a command of the bot's own
    after a fault. The body's state numbers a stand-in as the command made
    for its tick, so only the stand-in's report keeps its move from ending it
--]]

function Hearing._read(self: Bot, body: State.State, tick: number, stoodIn: boolean)
	local recent: { State.Command } = self._recent
	local newest: State.Command? = recent[1]

	if newest and body.posture ~= "Crouch" then
		local ran: State.Command? = recent[Sequence.difference(newest.number, body.command) + 1]
		if ran and ran.number == body.command and ran.crouch then
			self._measure.uncrouched += 1
		end
	end

	local recovery: Recovery? = self._recovering
	if not recovery then
		return
	end

	local position: vector = body.position
	if not stoodIn and across(self._at, position) > 0 then
		recovery.recovered += 1
		recovery.worst = math.max(recovery.worst, tick - self._since)
		self._recovering = nil

		return
	end

	self._at = position
end

-- Waits from a fault's end on a tick for its body to move on its own command, the wait before it left unrecovered
function Hearing._begin(self: Bot, recovery: Recovery, tick: number)
	local body: State.State? = self._body
	if not body then
		return
	end

	recovery.ended += 1
	self._recovering = recovery
	self._since = tick
	self._at = body.position
end

--[[
    Hears an OwnerState or an acknowledgment, each counted as heard and the
    acknowledgments apart: where the body stands and how fast it goes, and
    how far a hold has let it move. A bot handed its body reads them there
    as the message comes, the values the tick's full OwnerState carries
    while no tick has run since its relay; one with none decodes each full
    OwnerState, and an acknowledgment tells it nothing
--]]

function Hearing._hearOwner(self: Bot, data: buffer)
	local measure: Measure = self._measure
	local length: number = buffer.len(data)
	measure.heard += 1

	if length == OWNER_ACK_BYTES then
		measure.acks += 1
	end

	local body: State.State? = self._body
	local state: State.State = body or self._server
	if body == nil then
		if length == OWNER_ACK_BYTES then
			return
		end

		OwnerState.read(data, 0, length, state, nil, self._context.limits)
	end

	self._owned = true

	local position: vector = state.position
	local velocity: vector = state.velocity
	local speed: number = math.sqrt(velocity.x * velocity.x + velocity.z * velocity.z)

	self._position = position
	measure.first = measure.first or position
	measure.position = position
	measure.fastest = math.max(measure.fastest, speed)

	local start: vector? = self._start
	if self._open and start then
		self._moved = math.max(self._moved, across(start, position))
	end
end

-- Acknowledges a relay block: a newer sequence shifts the mask, and an older one sets its bit
function Hearing._hearRelay(self: Bot, data: buffer)
	local block: Block.Block = self._block
	Block.read(data, block)

	-- A bot draws nothing, so it acknowledges each block that arrives and never decodes its change records
	local sequence: number = block.sequence
	if not self._receiving then
		self._receiving = true
		self._acknowledged = sequence
		self._mask = 0

		return
	end

	local ahead: number = Sequence.difference(sequence, self._acknowledged)
	if ahead > 0 then
		if ahead > ACK_MASK_BITS then
			self._mask = 0
		else
			-- The old newest lands on the highest bit the shift leaves clear
			self._mask = bit32.band(bit32.bor(bit32.lshift(self._mask, ahead), bit32.lshift(1, ahead - 1)), MASK)
		end

		self._acknowledged = sequence
	elseif ahead < 0 and -ahead <= ACK_MASK_BITS then
		self._mask = bit32.bor(self._mask, bit32.lshift(1, -ahead - 1))
	end
end

return Hearing
