--[[
    The relay harness's bodies in the slot table, and what its anti-ESP
    gives for each pair: whether a slot is hidden from a viewer, the rows of
    answers a worker reads, and the send reason the taps are given
--]]

--!strict
local Bodies = {}

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Tread = Packages.Tread
local Constants = require(Tread.Constants)
local Relay = require(Tread.Server.Relay)
local Slots = require(Tread.Server.Slots)
local State = require(Tread.Step.State)
local Types = require(script.Parent.Parent.Config.Types.Harness)

local SLOTS: number = Constants.SLOTS
local BITS: number = 8 -- A byte's, each one slot's answer in a viewer's row of anti-ESP's answers
local ROW_BYTES: number = SLOTS // BITS
local ALL_SHOWN: number = 255 -- A row's byte with every slot's bit set

type Client = Types.Client
type Harness = Types.Harness
type Kind = Slots.Kind
type State = State.State
type Viewer = Relay.Viewer

--[[
    A body of a kind standing at a place in a slot of its own, with its
    entry set and a resting state on the ground
--]]

function Bodies.spawn(self: Harness, kind: Kind, position: vector): number
	local slot: number? = Slots.take(kind)
	if slot == nil then
		error(`No slot was free for a {kind}`)
	end

	Slots.setEntry(slot, { kind = kind, rig = "A" })

	local state: State = State.new()
	state.position = position
	state.mode = "Ground"
	state.grounded = true
	state.groundMaterial = Enum.Material.Grass
	self.states[slot] = state

	return slot
end

-- Takes a body out of the states and frees its slot
function Bodies.despawn(self: Harness, slot: number)
	self.states[slot] = nil
	self.commands[slot] = nil
	Slots.release(slot)
end

-- Sets whether anti-ESP hides a slot from a viewer
function Bodies.hide(self: Harness, client: Client, slot: number, hidden: boolean)
	self.hidden[client.viewer.key][slot] = hidden
end

--[[
    Anti-ESP's answers as the harness's isHidden gives them: every slot a
    sleeper's or body's kind with no team, so a worker's stand-in reads
    each pair from its bit, set unless hide hides the slot from the viewer,
    and no quiet bit, so every ask goes back as an ask
--]]

function Bodies._answers(
	self: Harness,
	viewers: { Viewer }
): { kinds: buffer, teams: buffer, visible: buffer, quiet: buffer }
	local visible: buffer = buffer.create(#viewers * ROW_BYTES)
	buffer.fill(visible, 0, ALL_SHOWN)

	for index: number, viewer: Viewer in viewers do
		local row: number = (index - 1) * ROW_BYTES
		for slot: number, hidden: boolean in self.hidden[viewer.key] or {} do
			if hidden then
				local at: number = row + slot // BITS
				buffer.writeu8(
					visible,
					at,
					bit32.band(buffer.readu8(visible, at), bit32.bnot(bit32.lshift(1, slot % BITS)))
				)
			end
		end
	end

	return { kinds = self.kinds, teams = self.teams, visible = visible, quiet = buffer.create(#viewers * ROW_BYTES) }
end

-- Sets the send reason anti-ESP gives the taps for a slot a viewer is sent or has withheld
function Bodies.reason(self: Harness, client: Client, slot: number, reason: string)
	self.reasons[client.viewer.key][slot] = reason
end

return Bodies
