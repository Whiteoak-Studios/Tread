--[[
    Each owner's connection on a relay tick: its OwnerState sent or its
    acknowledgment queued, its ping sampled, its viewer filled for the relay,
    and the commands it stepped that a shot rewinds to
--]]

--!strict
--!native
local CharacterTypes = require(script.Parent.Parent.Config.Types.Characters)
local Commands = require(script.Parent.Parent.Commands)
local Connections = require(script.Parent.Parent.Connections)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Guards = require(script.Parent.Guards)
local Hash = require(script.Parent.Parent.Parent.Codec.Hash)
local History = require(script.Parent.Parent.History)
local Math = require(script.Parent.Parent.Parent.Step.Math)
local OwnerState = require(script.Parent.Parent.Parent.Codec.OwnerState)
local Record = require(script.Parent.Parent.Parent.Codec.Record)
local Relay = require(script.Parent.Parent.Relay)
local Reports = require(script.Parent.Parent.Reports)
local Spectate = require(script.Parent.Parent.Spectate)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Taps = require(script.Parent.Parent.Taps)
local Types = require(script.Parent.Parent.Parent.Types)

local RECENT: number = Store.RECENT
local NUMBER_BYTES: number = Store.NUMBER_BYTES
local TICK_BYTES: number = Store.TICK_BYTES
local WAIT_BYTES: number = Store.WAIT_BYTES
local MILLISECONDS: number = Math.MILLISECONDS -- A second's, which a Move's interpolation delay counts in
local OWNER_ACK_BYTES: number = Constants.OWNER_ACK_BYTES -- An acknowledgment: OwnerState's command, tick and depth

type Connection = Connections.Connection
type Key = CharacterTypes.Key
type Self = Types.Character
type Setup = CharacterTypes.Setup
type StepState = State.State
type Viewer = Relay.Viewer

local States: { [number]: StepState } = Store.states
local Links: { [number]: Connection } = Store.links
local Viewers: { [number]: Viewer } = Store.viewers
local Departed: { [number]: boolean } = Store.departed
local Rejected: { [number]: boolean } = Store.rejected
local Accepted: { [number]: StepState } = {} -- Used only on a run with an invalid state
local ByKey: { [Key]: Self } = Store.byKey
local RecentNumbers: buffer = Store.recentNumbers
local RecentTicks: buffer = Store.recentTicks
local RecentWaits: buffer = Store.recentWaits
local RecentHeld: buffer = Store.recentHeld
local SampledAt: buffer = Store.sampledAt
local AckQueue: { Self } = Store.ackQueue
local AckBytes: buffer = Store.ackBytes

-- OwnerState is written here, then copied into a buffer of its exact length, kept once per length, which Volt copies
local OwnerScratch: buffer = buffer.create(Constants.MAX_OWNER_STATE)
local OwnerBuffers: { [number]: buffer } = {}

local ViewerList: { Viewer } = {} -- This relay tick's viewers, refilled in place

local Owners = {}

-- Where a slot's ring keeps the stepped command of a number, or nil when none of its last RECENT is numbered so
local function recent(slot: number, number: number): number?
	for at: number = 0, buffer.readu8(RecentHeld, slot) - 1 do
		local index: number = slot * RECENT + at
		if buffer.readu16(RecentNumbers, index * NUMBER_BYTES) == number then
			return index
		end
	end

	return nil
end

--[[
    The seconds a viewer's view lags the tick of the command its OwnerState
    names, as History.lag gives it from the connection's smoothed round
    trip, that command's queue wait, 0 when the ring has none, and the
    client's delay, the terms rewindFor reads for the same command
--]]

local function lagOf(slot: number, connection: Connection, command: number): number
	local index: number? = recent(slot, command)
	local wait: number = index and buffer.readf32(RecentWaits, index * WAIT_BYTES) or 0

	return History.lag(connection:rtt(), wait, Commands.delay(connection) / MILLISECONDS)
end

--[[
    Whether a client agrees with the OwnerState just written in the scratch:
    the command it names ran on its own tick, and its kept check is the hash
    of the bytes past an acknowledgment's, or its client is a bot's while
    bots.agree is on. A check of 0 is none, and each compare made against a
    real check is counted, with the ones that missed
--]]

local function agrees(connection: Connection, command: number, length: number): boolean
	local check: number? = Commands.check(connection, command)
	if check == nil then
		return false
	elseif connection:agrees() then
		return true
	elseif check == 0 then
		return false
	end

	Store.ownerChecked += 1
	if Hash.range(OwnerScratch, OWNER_ACK_BYTES, length - OWNER_ACK_BYTES) == check then
		return true
	end

	Store.ownerMismatches += 1

	return false
end

--[[
    Writes a character's OwnerState with its queue depth set, and fires it
    to its owner in a buffer of its exact length, or while checks are on
    and its client agrees queues its first bytes alone as an acknowledgment.
    The moderators watching it and the taps get the whole bytes either way
--]]

local function sendOwnerState(character: Self, key: Key, connection: Connection, setup: Setup)
	local slot: number = character._slot
	local state: StepState = States[slot]
	state.depth = Commands.depth(connection)

	-- The codec rejects a bad game block as well as a field outside its width. Never copy a partial write,
	-- acknowledge it or let it stop the next owner. Sampling and transport errors keep their own stage handling.
	local wrote: boolean, result: unknown = pcall(OwnerState.write, state, OwnerScratch, 0, setup.layout, setup.limits)
	if not wrote then
		if not Rejected[slot] then
			Rejected[slot] = true
			local at: vector = state.position
			warn(`OwnerState rejected {key.Name} in slot {slot} at {at}. Skipping it until it encodes again. {result}`)
			Reports.fire(key, "stage", "relay")
		end
		return
	end

	Rejected[slot] = nil
	local length: number = result :: number
	local data: buffer = OwnerBuffers[length] or buffer.create(length)
	OwnerBuffers[length] = data

	buffer.copy(data, 0, OwnerScratch, 0, length)

	if Store.checks and agrees(connection, state.command, length) then
		buffer.copy(AckBytes, slot * OWNER_ACK_BYTES, OwnerScratch, 0, OWNER_ACK_BYTES)
		Store.ackCount += 1
		AckQueue[Store.ackCount] = character
	else
		setup.sendOwner(key, data)
		Store.ownerFull += 1
	end

	-- The moderators watching it get the same bytes beside the looks it stepped
	Spectate.feed(key, data, length)

	if Taps.observing then
		local lag: number = lagOf(slot, connection, state.command)
		Taps.owner(key, Record.id(slot, character._generation), data, lag, setup.limits)
	end
end

--[[
    The owners' part's walk, once a relay tick: each character whose player
    is still here samples its ping and sends its OwnerState, or queues its
    acknowledgment
--]]

function Owners.send(relayTick: number, setup: Setup)
	for _, character: Self in Store.characterList do
		local slot: number = character._slot
		if character._live and not Departed[slot] then
			local connection: Connection = Links[slot]

			-- Handed the seconds since its last sample, more than a relay tick's after a run a catch-up skipped
			local sampled: number = buffer.readf64(SampledAt, slot * TICK_BYTES)
			buffer.writef64(SampledAt, slot * TICK_BYTES, relayTick)
			connection:sample((relayTick - sampled) / setup.relayRate)
			sendOwnerState(character, character.player, connection, setup)
		end
	end
end

-- The record encoder also reads the state word and position. Keep rejected bodies out of this run on both
-- paths, without touching authoritative state. Healthy runs still hand through the original table directly.
function Owners.states(): { [number]: StepState }
	if not next(Rejected) then
		-- Drop references to the other bodies once the last rejected slot has recovered or left.
		if next(Accepted) then
			table.clear(Accepted)
		end

		return States
	end

	table.clear(Accepted)
	for slot: number, state: StepState in States do
		if not Rejected[slot] then
			Accepted[slot] = state
		end
	end

	return Accepted
end

--[[
    The relay stage's viewers, once a relay tick: each character whose
    player is still here, with its acknowledgments, its newest look and
    delay and the target it spectates, in the one list refilled in place
--]]

function Owners.viewers(): { Viewer }
	local count: number = 0

	for _, character: Self in Store.characterList do
		local slot: number = character._slot
		if character._live and not Departed[slot] and not Rejected[slot] then
			local connection: Connection = Links[slot]
			local viewer: Viewer = Viewers[slot]
			local acknowledged: number, received: number = Commands.acknowledged(connection)

			viewer.position = States[slot].position
			viewer.acknowledged = acknowledged
			viewer.received = received
			viewer.target = Spectate.targetOf(character.player)
			viewer.look = Commands.look(connection)
			viewer.delay = Commands.delay(connection)

			count += 1
			ViewerList[count] = viewer
		end
	end

	for index: number = #ViewerList, count + 1, -1 do
		ViewerList[index] = nil
	end

	return ViewerList
end

--[[
    The render time a shot rewinds to, from one of the last RECENT commands
    the player's character stepped and the shot's claimed render time, and
    whether the claim was inside the band; a claim outside it is reported
    as band with its offset

    @ command | the number of the command the shot rode in, a u16
    @ renderTime | relay ticks with their fraction, the whole ticks full or their low 16 bits
--]]

function Owners.rewindFor(key: Key, command: number, renderTime: number): (number, boolean)
	Guards.running("server:rewindFor")

	local character: Self? = ByKey[key]
	if not character then
		error(`server:rewindFor takes a player with a character, and {Guards.nameOf(key)} has none`, 2)
	elseif type(command) ~= "number" then
		error(`server:rewindFor takes the command's number, not a {typeof(command)}`, 2)
	end

	local slot: number = character._slot
	local index: number? = recent(slot, command)
	if index == nil then
		error(
			`server:rewindFor takes one of the last {RECENT} commands the character stepped, and {command} is none`,
			2
		)
	end

	local connection: Connection = Links[slot]
	local tick: number = buffer.readf64(RecentTicks, index * TICK_BYTES)
	local wait: number = buffer.readf32(RecentWaits, index * WAIT_BYTES)
	local delay: number = Commands.delay(connection) / MILLISECONDS

	local time: number, inside: boolean, offset: number =
		History.rewindFor(tick, connection:rtt(), connection:jitter(), wait, delay, renderTime)
	if not inside then
		Reports.fire(key, "band", offset)
	end

	return time, inside
end

--[[
    The OwnerStates sent in full and as acknowledgments since start, and
    the compares made against a real check with how many of them missed,
    running counts that stats reads the change of
--]]

function Owners.counts(): (number, number, number, number)
	return Store.ownerFull, Store.ownerAcks, Store.ownerChecked, Store.ownerMismatches
end

return Owners
