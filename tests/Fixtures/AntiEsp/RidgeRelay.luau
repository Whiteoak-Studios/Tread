--[[
    A player on Volt's mock watches one bot across the ridge. The case sets
    the schedule's clock and reads the player's received relay blocks, with
    the current records and the older records on a reveal counted separately
--]]

--!strict
local Ridge = require("./Ridge")
local Rig = require("../Server/Rig")

local VIEWER: number = -6 -- X on one side of the ridge
local TARGET: number = 6 -- X on the other
local ID_BYTES: number = 2
local AGE_BYTES: number = 1
local DELAY: number = 100 -- Milliseconds the client reports on a Move
local NO_COMMAND: number = 0
local NO_MASK: number = 0 -- One block per turn, acknowledged immediately

export type RidgeRelay = {
	rig: Rig.Rig,
	server: any,
	viewer: any,
	bot: any,
	watching: any,
	target: any,
	ready: boolean,
	calls: number,
	hits: number,
	now: number,
	blocks: { buffer },
	baseline: any,
	client: any,
}

type Read = {
	reason: string,
	sent: boolean,
	past: { vector },
	ages: { number },
	reveals: number,
	hides: number,
	positions: { vector },
}

type Expected = {
	reason: string,
	current: number,
	past: number,
	reveals: number?,
	hides: number?,
	z: number?,
}

local RidgeRelay = {}

--[[
    Starts a server and joins its one listening player. An acknowledgment
    for each block prevents an earlier reveal repeating on later checks
--]]

function RidgeRelay.new(): RidgeRelay
	local state: RidgeRelay
	local rig: Rig.Rig = Rig.new(function (_: any, settings: any)
		settings.antiEsp.include = {}
		settings.antiEsp.terrainBlocked = function (origin: Vector3, direction: Vector3): boolean
			state.calls += 1
			if not state.ready then
				error("The ridge is not ready")
			end

			if Ridge.blocked(origin, direction) then
				state.hits += 1
				return true
			end

			return false
		end

		settings.relay.past = true
	end)

	-- The clock read by the actual server stage that passes now into anti-ESP
	local scope: any = getfenv(rig.Server.start)
	scope.os = {
		clock = function (): number
			return state and state.now or 0
		end,
	}

	local server: any = rig:start()
	local client: any = rig:require(rig.tread.Network.Client)
	local viewer: any = rig.mock.players[1]
	local bot: any = rig.mock:addBot("Across")
	local blocks: { buffer } = {}
	client.Relay.on(function (data: buffer)
		table.insert(blocks, data)
	end)
	client.flush()
	rig:deliver()

	local Change: any = rig:require(rig.tread.Codec.Change)
	state = {
		rig = rig,
		server = server,
		viewer = viewer,
		bot = bot,
		watching = server:create(viewer, rig:at(VIEWER, 0)),
		target = server:create(bot, rig:at(TARGET, 0)),
		ready = true,
		calls = 0,
		hits = 0,
		now = 0,
		blocks = blocks,
		baseline = Change.store(),
		client = client,
	}

	return state
end

--[[
    Moves the bot in the fixture without cutting its history at a teleport.
    Each command steps this same state and the relay encodes it
--]]

function RidgeRelay.move(s: RidgeRelay, z: number)
	local rig: Rig.Rig = s.rig
	local Characters: any = rig:require(rig.tread.Server.Characters)
	local state: any = Characters.stateOf(s.target)
	state.position = vector.create(TARGET, state.position.y, z)
end

--[[
    Runs one server tick and reads each block reaching the client. Only the
    target can have a record, so even a record from another life fails
--]]

local function readTurn(s: RidgeRelay, now: number): Read
	local rig: Rig.Rig = s.rig
	local tread: any = rig.tread
	local Block: any = rig:require(tread.Codec.Block)
	local Change: any = rig:require(tread.Codec.Change)
	local Record: any = rig:require(tread.Codec.Record)
	local Constants: any = rig:require(tread.Constants)
	local AntiEsp: any = rig:require(tread.Server.AntiEsp)
	local Relay: any = rig:require(tread.Server.Relay)
	local slot: number = s.target._slot
	local id: number = Record.id(slot, s.target._generation)

	table.clear(s.blocks)
	s.now = now
	s.calls = 0
	s.hits = 0
	rig:tick(1)
	rig:deliver()

	local read: Read = {
		reason = AntiEsp.reason(s.viewer, slot),
		sent = Relay.isSent(s.viewer, slot),
		past = {},
		ages = {},
		reveals = 0,
		hides = 0,
		positions = {},
	}

	for _, data: buffer in s.blocks do
		local block: any = Block.new()
		Block.read(data, block)

		for index: number = 1, block.recordCount do
			local at: number = block.records[index]
			assert(buffer.readu16(data, at) == id, "A current record named the wrong life")
			Change.keep(s.baseline, block.tick, data, at)
			local position: vector = Record.readPosition(data, at + ID_BYTES)
			table.insert(read.positions, position)
		end
		for index: number = 1, block.changeCount do
			local at: number = block.changeOffsets[index]
			assert(buffer.readu16(data, at) == id, "A change named the wrong life")
			local base: number = block.tick - buffer.readu8(data, at + Constants.CHANGE_BASE_AT)
			local before: buffer?, offset: number = Change.find(s.baseline, id, base)
			assert(before, "The client never received the baseline")
			local record: buffer = buffer.create(Constants.RECORD_BYTES)
			Change.read(data, at, before, offset, record, 0)
			Change.keep(s.baseline, block.tick, record, 0)
			local position: vector = Record.readPosition(record, ID_BYTES)
			table.insert(read.positions, position)
		end
		for index: number = 1, block.revealCount do
			local reveal: any = block.reveals[index]
			assert(Record.id(reveal.slot, reveal.generation) == id, "A reveal named the wrong life")
			for past: number = 1, reveal.pastCount or 0 do
				local at: number = reveal.pastAt + (past - 1) * Constants.PAST_BYTES
				table.insert(read.ages, buffer.readu8(data, at))
				local position: vector = Record.readPosition(data, at + AGE_BYTES + ID_BYTES)
				table.insert(read.past, position)
			end
		end

		read.reveals += block.revealCount
		read.hides += block.hideCount
		s.client.Move.fire(NO_COMMAND, block.sequence, NO_MASK, DELAY, {})
		s.client.flush()
		rig:deliver()
	end

	return read
end

-- The next life on the same bot, with no team given yet
function RidgeRelay.respawn(s: RidgeRelay)
	s.target:destroy()
	s.target = s.server:create(s.bot, s.rig:at(TARGET, 0))
end

--[[
    Checks the sent set and what arrived independently. A current record can
    be a whole or a change. Every older record expected here was taken while
    the bot was still behind the ridge, oldest first
--]]

function RidgeRelay.check(s: RidgeRelay, now: number, expected: Expected)
	local read: Read = readTurn(s, now)
	local label: string = `At {now} s, {read.reason}, sent {read.sent}`
	assert(
		read.reason == expected.reason and read.sent == (expected.current == 1),
		`{label}, expected {expected.reason}`
	)
	assert(
		#read.positions == expected.current and #read.past == expected.past,
		`{label}, received {#read.positions} current and {#read.past} past records`
	)
	assert(
		read.reveals == (expected.reveals or 0) and read.hides == (expected.hides or 0),
		`{label}, received {read.reveals} reveals and {read.hides} hides`
	)

	for _, position: vector in read.positions do
		assert(position.x == TARGET and position.z == (expected.z or 0), `{label}, current position {position}`)
	end

	for index: number, position: vector in read.past do
		local age: number = read.ages[index]
		assert(
			age == #read.past - index + 1 and position.x == TARGET and position.z == 0,
			`{label}, past record {index} was age {age} at {position}`
		)
	end
end

return RidgeRelay
