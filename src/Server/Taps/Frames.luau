--[[
    The frame taps, merged onto Taps: the blocks the relay sends or holds
    back for each viewer a sink observes, with each record's reason and the
    OwnerState and looks kept beside them, and each relay tick's frames
--]]

--!strict
--!native
local Frames = {}

local Block = require(script.Parent.Parent.Parent.Codec.Block)
local Command = require(script.Parent.Parent.Parent.Codec.Command)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Feed = require(script.Parent.Parent.Parent.Codec.Feed)
local Math = require(script.Parent.Parent.Parent.Step.Math)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Tap = require(script.Parent.Parent.Parent.Codec.Tap)
local TapTypes = require(script.Parent.Parent.Config.Types.Taps)
local Types = require(script.Parent.Parent.Parent.Types)

local SLOTS: number = Constants.SLOTS
local MILLISECONDS: number = Math.MILLISECONDS -- A second's, which a frame's view lag counts in
local MAX_LAG: number = 2 ^ 16 - 1 -- The milliseconds a frame's u16 view lag holds, a longer lag held at it

type Command = State.Command
type Key = TapTypes.Key
type Limits = Command.Limits
type Listener<T> = Store.Listener<T>
type Observer = Store.Observer
type Reason = Tap.Reason
type Setup = Store.Setup
type Sink = Types.Sink

local Observers: { [Key]: Observer } = Store.observers
local Withholders: { [Key]: Observer } = Store.withholders

local Reasons: { Reason } = {} -- The send reasons of the block a tap is taking, refilled for each
local Ready: { Observer } = {} -- This tick's observers, beside their frames, while their sinks are called
local Built: { buffer } = {}

-- Fills Reasons with why each record of a block went, as anti-ESP answers for the viewer whose view it is
local function explain(key: Key, block: Block.Block, setup: Setup)
	local reason: (key: Key, slot: number) -> Reason = setup.reason
	local records: { number } = block.records
	local data: buffer = block.recordData

	for index: number = 1, block.recordCount do
		Reasons[index] = reason(key, buffer.readu16(data, records[index]) % SLOTS)
	end
end

-- Adds a block with the reasons Reasons holds to an observer's frame, its body grown when it would pass the end
local function append(observer: Observer, data: buffer, records: number)
	local needed: number = observer.filled + Tap.blockBytes(buffer.len(data), records)
	local body: buffer = observer.body

	if needed > buffer.len(body) then
		local grown: buffer = buffer.create(math.max(needed, buffer.len(body) * 2))
		buffer.copy(grown, 0, body, 0, observer.filled)
		observer.body = grown
	end

	observer.filled = Tap.writeBlock(observer.body, observer.filled, data, Reasons, records)
	observer.blocks += 1
end

--[[
    Whether a sink observes the blocks of any of the first count keys, which
    the relay asks before it builds a block's tap copy
--]]

function Frames.observes(keys: { Key }, count: number): boolean
	for index: number = 1, count do
		if Observers[keys[index]] ~= nil then
			return true
		end
	end

	return false
end

--[[
    The relay's tap on each block it sends: for every one of its recipients
    a sink observes, the block's bytes and each record's reason, which
    anti-ESP gives for the first recipient, the viewer whose view it is
--]]

function Frames.relayed(keys: { Key }, count: number, block: Block.Block, data: buffer)
	local setup: Setup = Store.setup("Taps.relayed")
	local explained: boolean = false

	for index: number = 1, count do
		local observer: Observer? = Observers[keys[index]]
		if observer then
			if not explained then
				explain(keys[1], block, setup)
				explained = true
			end

			append(observer, data, block.recordCount)
		end
	end
end

--[[
    The relay's tap on each withheld block it sends for a target, which the
    sinks observing the target's withheld records take, each record's
    reason the one anti-ESP gives for holding it back from the target
--]]

function Frames.withheld(target: Key, block: Block.Block, data: buffer)
	local setup: Setup = Store.setup("Taps.withheld")

	local observer: Observer? = Withholders[target]
	if observer then
		explain(target, block, setup)
		append(observer, data, block.recordCount)
	end
end

--[[
    The relay stage's tap on each OwnerState it sends, kept for the frame of
    the viewer it went to, with the slot and generation of its character,
    the viewer's view lag in milliseconds, held at a u16's top, and the
    game's limits its looks step to

    @ lag | the seconds History.lag gives for the OwnerState's last command, 0 when left out
--]]

function Frames.owner(key: Key, id: number, data: buffer, lag: number?, limits: Limits?)
	local observer: Observer? = Observers[key]
	if not observer then
		return
	end

	local length: number = buffer.len(data)
	local kept: buffer = observer.owner or buffer.create(Constants.MAX_OWNER_STATE)
	observer.owner = kept

	buffer.copy(kept, 0, data, 0, length)
	observer.ownerLength = length
	observer.ownerId = id
	observer.lag = math.clamp(math.round((lag or 0) * MILLISECONDS), 0, MAX_LAG)
	observer.limits = limits
end

--[[
    Forgets the OwnerState every observer keeps for its next frame, for a
    relay tick whose OwnerStates went out and whose run a later tick
    skipped, so no frame carries another tick's. The looks stay, for the
    next frame to carry
--]]

function Frames.dropOwners()
	for _, observer: Observer in Observers do
		observer.ownerLength = 0
		observer.lag = 0
	end
end

--[[
    The simulate stage's tap on each command a character stepped, its look
    kept for the frame of the viewer whose character it is, newest first,
    the oldest dropped past a Move's worth as the feed drops it. A viewer
    no sink observes keeps nothing
--]]

function Frames.stepped(key: Key, command: Command)
	local observer: Observer? = Observers[key]
	if not observer then
		return
	end

	observer.count = Feed.push(observer.looks, observer.count, command)
end

-- Runs where a sink's error was raised, so its warning keeps the sink's stack
local function warnSink(message: unknown)
	warn(`A tap's sink threw, and the other sinks still ran: {debug.traceback(tostring(message), 2)}`)
end

-- An observer's frame for the tick, its run's blocks, OwnerState and looks emptied for the next
local function frameOf(observer: Observer, tick: number): buffer
	local frame: buffer = Tap.frame(
		tick,
		observer.blocks,
		observer.body,
		observer.filled,
		observer.owner,
		observer.ownerLength,
		observer.ownerId,
		observer.lag,
		observer.looks,
		observer.count,
		observer.limits
	)

	observer.filled = 0
	observer.blocks = 0
	observer.ownerLength = 0
	observer.lag = 0
	observer.count = 0

	return frame
end

--[[
    Ends the relay tick for the taps: every observed viewer's frame is made,
    then handed to each of its sinks under its own xpcall, so one that
    throws is warned with its stack and stops nothing else

    @ tick | the relay tick as the server counts it, unwrapped
--]]

function Frames.finish(tick: number)
	local count: number = 0

	-- Every frame is made before any sink runs, so a sink that connects or disconnects one changes no frame
	for _, observer: Observer in Observers do
		count += 1
		Ready[count] = observer
		Built[count] = frameOf(observer, tick)
	end

	for _, observer: Observer in Withholders do
		count += 1
		Ready[count] = observer
		Built[count] = frameOf(observer, tick)
	end

	for index: number = 1, count do
		local sinks: { Listener<Sink> } = Ready[index].sinks
		local frame: buffer = Built[index]

		Ready[index] = nil
		Built[index] = nil

		for _, listener: Listener<Sink> in sinks do
			if listener.connected then
				xpcall(listener.callback, warnSink, tick, frame)
			end
		end
	end
end

return Frames
