--[[
    The change taps, merged onto Taps: every command a character steps and
    every change to the reliable state, for their callbacks, and that
    state's snapshot
--]]

--!strict
--!native
local Changes = {}

local Constants = require(script.Parent.Parent.Parent.Constants)
local Engine = require(script.Parent.Parent.Parent.Step.Engine)
local Public = require(script.Parent.Parent.Parent.Step.Public)
local Slots = require(script.Parent.Parent.Slots)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Tap = require(script.Parent.Parent.Parent.Codec.Tap)
local TapTypes = require(script.Parent.Parent.Config.Types.Taps)
local Types = require(script.Parent.Parent.Parent.Types)

local SLOTS: number = Constants.SLOTS

type Change = Types.Change
type Changed = TapTypes.Changed
type Character = Types.Character
type Command = State.Command
type Listener<T> = Store.Listener<T>
type PublicState = Public.State
type Setup = Store.Setup
type SlotEntry = Types.SlotEntry
type Stepped = TapTypes.Stepped

--[[
    Tap 4's snapshot: every taken slot, in slot order, with its generation,
    kind, rig mode, look and held item, in a new buffer
--]]

function Changes.snapshot(): buffer
	local setup: Setup = Store.setup("server:snapshot")
	local entries: { Tap.Entry } = {}

	for slot: number = 0, SLOTS - 1 do
		local generation: number, entry: Slots.Entry? = Slots.get(slot)
		if entry then
			local look: buffer, held: buffer = setup.wearing(slot)
			table.insert(entries, {
				slot = slot,
				generation = generation,
				kind = entry.kind,
				rig = entry.rig,
				look = look,
				held = held,
			})
		end
	end

	return Tap.writeSnapshot({ hash = setup.hash, slots = entries })
end

-- Runs where a command callback's error was raised, so its warning keeps the callback's stack
local function warnCommand(message: unknown)
	warn(`A command callback threw, and the other callbacks still ran: {debug.traceback(tostring(message), 2)}`)
end

--[[
    The simulate stage's tap on each command a character stepped, with the
    simulation tick it ran on, unwrapped, whether it was a stand-in, and
    the character's public state after the step
--]]

function Changes.command(character: Character, tick: number, command: Command, isStandIn: boolean, state: PublicState)
	local listeners: { Listener<Stepped> } = Store.commandListeners

	for index: number = 1, #listeners do
		local listener: Listener<Stepped> = listeners[index]
		if listener.connected then
			xpcall(listener.callback, warnCommand, character, tick, command, isStandIn, state)
		end
	end
end

-- Runs where a change callback's error was raised, so its warning keeps the callback's stack
local function warnChange(message: unknown)
	warn(`A reliable change callback threw, and the other callbacks still ran: {debug.traceback(tostring(message), 2)}`)
end

-- Tells every change callback of one change, each under its own xpcall
local function changed(change: Change)
	local listeners: { Listener<Changed> } = Store.reliableListeners

	for index: number = 1, #listeners do
		local listener: Listener<Changed> = listeners[index]
		if listener.connected then
			xpcall(listener.callback, warnChange, change)
		end
	end
end

-- A slot table entry as a change reports it, with the look and held item the slot wears now, nil for a free slot
local function entryOf(slot: number, generation: number, entry: Slots.Entry?, setup: Setup): SlotEntry?
	if entry == nil then
		return nil
	end

	local look: buffer, held: buffer = setup.wearing(slot)

	return {
		generation = generation,
		kind = entry.kind,
		rig = entry.rig,
		look = look,
		held = held,
	}
end

--[[
    The slot table's tap on each change: a slot taken, changed in kind or
    rig, or freed, its entry before and after with the look and held item
    the slot wears as it changes
--]]

function Changes.slot(slot: number, generation: number, previous: Slots.Entry?, current: Slots.Entry?)
	local setup: Setup = Store.setup("Taps.slot")

	changed({
		slot = slot,
		kind = "slot",
		previous = entryOf(slot, generation, previous, setup),
		current = entryOf(slot, generation, current, setup),
	})
end

--[[
    The relay's tap on each look it is given for a slot's life, the look
    before it empty while none was set for that life
--]]

function Changes.look(slot: number, previous: buffer, current: buffer)
	changed({ slot = slot, kind = "look", previous = previous, current = current })
end

--[[
    The relay's tap on each held item it packs for a slot that differs from
    the one before, each empty while nothing is held
--]]

function Changes.held(slot: number, previous: buffer, current: buffer)
	changed({ slot = slot, kind = "held", previous = previous, current = current })
end

--[[
    The death's tap: the dying slot, the dying character's and the body's
    u16 slot and generation, and the push, a unit vector or zero for none
--]]

function Changes.death(slot: number, character: number, body: number, push: vector)
	changed({
		slot = slot,
		kind = "death",
		previous = nil,
		current = { character = character, body = body, push = Engine.toVector3(push) },
	})
end

return Changes
