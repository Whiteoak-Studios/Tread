--[[
    The replay of a round's worker turns through the front's own ports, in
    viewer order: each turn's asks of anti-ESP and its marks, then its
    blocks, taps, heard sequences and withheld blocks
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Codec.Block)
local Clocks = require(script.Parent.Clocks)
local Store = require(script.Parent.Store)
local Taps = require(script.Parent.Parent.Taps)
local Turn = require(script.Parent.Turn)
local Types = require(script.Parent.Parent.Config.Types.Relay)
local Wire = require(script.Parent.Wire)

local CLOCK_AT: { [string]: number } = Clocks.CLOCK_AT -- Each section's offset in a run's clocks

type Caps = Types.Caps
type Clock = Types.Clock
type Copy = Wire.Copy
type Dispatch = Types.Dispatch
type Key = Types.Key
type Passed = Types.Passed
type Ports = Types.Ports
type Reader = Wire.Reader
type Viewer = Types.Viewer
type Worker = Types.Worker

local Walk: buffer = Turn.world.walk
local Heard: { [Key]: number } = Store.heard
local Hosts: { Worker } = Store.hosts
local Keys: { [number]: Key } = Store.keys
local Copies: { [Key]: Copy } = Store.copies
local Dispatch: Dispatch = Store.dispatch
local Caps: Caps = Store.caps
local Ports: Ports = Store.ports
local Clock: Clock = Clocks.clock

-- A worker turn's recipients as keys, then its watchers alone, and its asks' and then its marks' walk places, the
-- marks turned into slots in place
local Recipients: { Key } = {}
local Watchers: { Key } = {}
local Places: { number } = {}

local Replay = {}

-- Each of the first count keys' clients was sent the block of a sequence
local function hear(keys: { Key }, count: number, sequence: number)
	for index: number = 1, count do
		Heard[keys[index]] = sequence
	end
end

Replay.hear = hear

-- The ports that reach the taps, each reading its member of Taps at the call and never at start, so nothing of Taps
-- past its flag is reached while no sink observes
local function relayed(keys: { Key }, count: number, block: Block.Block, data: buffer)
	Taps.relayed(keys, count, block, data)
end

Replay.relayed = relayed

-- The tap on a withheld block, which goes to its target's sinks
local function tapWithheld(target: Key, block: Block.Block, data: buffer)
	Taps.withheld(target, block, data)
end

Replay.tapWithheld = tapWithheld

-- Cuts a kept list back to its first count entries
local function trim<T>(list: { T }, count: number)
	for index: number = #list, count + 1, -1 do
		list[index] = nil
	end
end

-- Adds seconds to the section of the running run's clocks at an offset
local function add(at: number, seconds: number)
	buffer.writef64(Clock.laps, at, buffer.readf64(Clock.laps, at) + seconds)
end

-- Adds the seconds since the lap being timed began to a section of the running run's clocks, and begins the next lap
local function lap(name: string)
	local now: number = os.clock()
	add(CLOCK_AT[name], now - Clock.from)
	Clock.from = now
end

--[[
    Replays one worker turn through the front's own ports, as its turn
    called them: its asks of anti-ESP in walk order, then its marks' slots
    in walk order in one call to asked, then its blocks, taps, heard
    sequences and withheld blocks, to its recipients by key

    @ isHidden | each port as start handed it in, read once a round
--]]

local function replay(
	viewer: Viewer,
	reader: Reader,
	isHidden: (viewer: Viewer, slot: number) -> boolean,
	asked: (viewer: Viewer, slots: { number }, count: number) -> (),
	send: (keys: { Key }, data: buffer) -> (),
	sendWithheld: (keys: { Key }, data: buffer) -> ()
)
	local clocked: boolean = Clock.on
	local count: number = reader.recipientCount
	local recipients: { number } = reader.recipients

	for index: number = 1, count do
		local key: Key? = Keys[recipients[index]]
		if key == nil then
			error("A relay worker's result names a recipient the front holds no key for")
		end

		Recipients[index] = key
		if index > 1 then
			Watchers[index - 1] = key
		end
	end

	trim(Recipients, count)
	trim(Watchers, count - 1)

	for index: number = 1, Wire.asks(reader, Places) do
		isHidden(viewer, buffer.readu16(Walk, Places[index] * 2))
	end

	-- A mark only stamps its pair asked, which no ask of another pair reads, so the marks follow the turn's asks
	local marks: number = Wire.marks(reader, Places)
	if marks > 0 then
		for index: number = 1, marks do
			Places[index] = buffer.readu16(Walk, Places[index] * 2)
		end

		asked(viewer, Places, marks)
	end

	if clocked then
		lap("asks")
	end

	local kind: number = Wire.nextEvent(reader)
	while kind ~= 0 do
		if kind == Wire.SEND then
			send(Recipients, reader.block)
		elseif kind == Wire.RELAYED then
			relayed(Recipients, count, reader.tap, reader.block)
		elseif kind == Wire.HEARD then
			hear(Recipients, count, reader.sequence)
		elseif kind == Wire.WITHHELD then
			sendWithheld(Watchers, reader.block)
		else
			tapWithheld(Recipients[1], reader.tap, reader.block)
		end

		kind = Wire.nextEvent(reader)
	end

	if clocked then
		lap("sends")
	end
end

--[[
    Replays the round's worker turns in viewer order, each turn's asks,
    blocks and taps, up to one that threw or whose worker's run threw, and
    gives the first failure's text, nil for none. A viewer the run's budget
    left took no turn, so in its place it is passed to anti-ESP, inside the
    hold, with the slots its copy tracks, so the pairs its last turn asked
    about stay asked
--]]

function Replay.replayTurns(viewers: { Viewer }): string?
	local homes: { number } = Dispatch.homes
	local places: { number } = Dispatch.places
	local watched: { Key | false } = Dispatch.watched
	local budgeted: boolean = Caps.running ~= nil
	local passed: Passed? = Caps.passed
	local isHidden: (viewer: Viewer, slot: number) -> boolean = Ports.isHidden
	local asked: (viewer: Viewer, slots: { number }, count: number) -> () = Ports.asked
	local send: (keys: { Key }, data: buffer) -> () = Ports.send
	local sendWithheld: (keys: { Key }, data: buffer) -> () = Ports.sendWithheld

	local failure: string? = nil
	for index: number, viewer: Viewer in viewers do
		local home: number = homes[index]
		if watched[index] ~= false or home == 0 then
			continue
		elseif budgeted and Caps.away[viewer.key] then
			local copy: Copy? = Copies[viewer.key]
			if copy == nil then
				error("A relay viewer on a worker was left with no copy of its view")
			elseif passed then
				passed(viewer, copy.tracked, #copy.tracked)
			end
		else
			local host: Worker = Hosts[home]
			failure = host.failure
			if failure ~= nil then
				break
			end

			local reader: Reader = host.reader
			if not Wire.nextTurn(reader) or reader.place ~= places[index] then
				error("A relay worker's result holds its turns out of the front's order")
			end

			replay(viewer, reader, isHidden, asked, send, sendWithheld)
			if reader.failed == reader.place then
				failure = reader.failure
				break
			end
		end
	end

	-- A worker that took no turn still raises what its run threw
	for _, host: Worker in Hosts do
		if failure == nil and host.failure ~= nil then
			failure = host.failure
		end
	end

	return failure
end

return Replay
