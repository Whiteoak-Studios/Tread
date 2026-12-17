--[[
    How the relay harness's clients read what they are sent: each block and
    withheld block handed to the keys it went to and read as a client reads
    it, the packed bytes a look entry carries, and lookups over what was read
--]]

--!strict
local Reads = {}

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Tread = Packages.Tread
local Block = require(Tread.Codec.Block)
local Change = require(Tread.Codec.Change)
local Constants = require(Tread.Constants)
local Fields = require(Tread.Codec.Fields)
local Record = require(Tread.Codec.Record)
local Sequence = require(Tread.Codec.Sequence)
local State = require(Tread.Step.State)
local Types = require(script.Parent.Parent.Config.Types.Harness)

local RECORD_BYTES: number = Constants.RECORD_BYTES
local PAST_BYTES: number = Constants.PAST_BYTES
local SLOTS: number = Constants.SLOTS
local BASE_AT: number = Constants.CHANGE_BASE_AT -- A change record's base, after its slot and generation

type Client = Types.Client
type Harness = Types.Harness
type Look = Types.Look
type Network = Types.Network
type Past = Types.Past
type Seen = Types.Seen
type Values = State.Values
type Withheld = Types.Withheld

--[[
    Hands a block to every key it went to: over the mock in one fireList
    for its player, else straight to each client as a copy of its own
--]]

function Reads._deliver(self: Harness, keys: { any }, data: buffer)
	table.insert(self.sends, table.clone(keys))

	local network: Network? = self.network
	for _, key: any in keys do
		if network and key == network.player then
			network.server.Relay.fireList(keys, data)
		else
			self:_receive(key, buffer.fromstring(buffer.tostring(data)))
		end
	end
end

-- Hands a withheld block to every key it went to, as a block is handed
function Reads._withhold(self: Harness, keys: { any }, data: buffer)
	table.insert(self.withheldSends, table.clone(keys))

	local network: Network? = self.network
	for _, key: any in keys do
		if network and key == network.player then
			network.server.Withheld.fireList(keys, data)
		else
			self:_readWithheld(key, buffer.fromstring(buffer.tostring(data)))
		end
	end
end

-- The look entries of a block read, each part present as its packed bytes
local function readLooks(data: buffer, block: Block.Block): { Look }
	local looks: { Look } = {}

	for index: number = 1, block.lookCount do
		local look: Block.Look = block.looks[index]
		local read: Look = { slot = look.slot, generation = look.generation }

		if look.look then
			read.look = buffer.readstring(data, look.lookAt, look.lookLength)
		end

		if look.held then
			read.held = buffer.readstring(data, look.heldAt, look.heldLength)
		end

		table.insert(looks, read)
	end

	return looks
end

-- The past records a block's reveal carries, as a client read them
local function readPast(data: buffer, reveal: Block.Reveal): Past
	local past: Past = { slot = reveal.slot, ages = {}, raws = {} }
	local at: number = reveal.pastAt or 0

	for index: number = 1, reveal.pastCount or 0 do
		past.ages[index] = buffer.readu8(data, at)
		past.raws[index] = buffer.readstring(data, at + 1, RECORD_BYTES)
		at += PAST_BYTES
	end

	return past
end

-- A client reads one block, unless it is one it is set to lose
function Reads._receive(self: Harness, key: any, data: buffer)
	local client: Client = self.clients[key]
	local view: Seen = client.seen
	table.insert(view.sizes, buffer.len(data))

	if client.lose > 0 then
		client.lose -= 1
		view.lost += 1

		return
	end

	local block: Block.Block = Block.new()
	Block.read(data, block)

	table.insert(view.sequences, block.sequence)
	client.received[block.sequence] = true
	if client.newest == 0 or Sequence.difference(block.sequence, client.newest) > 0 then
		client.newest = block.sequence
	end

	local slots: { reveals: { number }, looks: { number }, records: { number } } =
		{ reveals = {}, looks = {}, records = {} }
	table.insert(view.blocks, slots)

	for index: number = 1, block.revealCount do
		local reveal: Block.Reveal = block.reveals[index]
		client.drawn[reveal.slot] = { generation = reveal.generation, kind = reveal.kind }
		table.insert(view.reveals, table.clone(reveal))
		table.insert(view.pasts, readPast(data, reveal))
		table.insert(slots.reveals, reveal.slot)
	end

	for index: number = 1, block.hideCount do
		local hide: Block.Hide = block.hides[index]
		local drawn: { generation: number, kind: Block.Kind }? = client.drawn[hide.slot]
		if drawn and drawn.generation == hide.generation then
			client.drawn[hide.slot] = nil
		end

		table.insert(view.hides, table.clone(hide))
	end

	for _, look: Look in readLooks(data, block) do
		table.insert(view.looks, look)
		table.insert(slots.looks, look.slot)
	end

	for index: number = 1, block.footstepCount do
		local step: Block.Footstep = { at = vector.zero, kind = "Walk", material = Enum.Material.Air }
		Block.readFootstep(data, block.footsteps[index], step)
		table.insert(view.footsteps, step)
	end

	-- Each record kept at the run's tick, which every block of the run samples, so a later change finds its baseline
	for index: number = 1, block.recordCount do
		self:_keep(client, data, block.records[index], slots.records)
	end

	for index: number = 1, block.changeCount do
		local at: number = block.changeOffsets[index]
		local id: number = buffer.readu16(data, at)
		local base: number = buffer.readu8(data, at + BASE_AT)
		local baseline: buffer?, baselineAt: number = Change.find(client.store, id, self.tick - base)
		if not baseline then
			error(`A change of character {id} named tick {self.tick - base}, whose record its client never kept`)
		end

		local whole: buffer = buffer.create(RECORD_BYTES)
		Change.read(data, at, baseline, baselineAt, whole, 0)

		table.insert(view.changes, {
			slot = id % SLOTS,
			base = base,
			bytes = buffer.readstring(data, at, block.changeLengths[index]),
		})
		self:_keep(client, whole, 0, slots.records)
	end
end

-- A client reads one whole record, a block's or one a change decoded to, and keeps it for the changes after it
function Reads._keep(self: Harness, client: Client, data: buffer, at: number, slots: { number })
	local record: Record.Record = Record.new()
	Record.read(data, at, record, self.limits)

	table.insert(client.seen.records, record)
	table.insert(client.seen.raws, buffer.readstring(data, at, RECORD_BYTES))
	table.insert(slots, record.slot)
	Change.keep(client.store, self.tick, data, at)
end

--[[
    A client reads one withheld block, which never moves its acknowledgment,
    refusing one with reveals, hides, steps or change records
--]]

function Reads._readWithheld(self: Harness, key: any, data: buffer)
	local client: Client = self.clients[key]
	local block: Block.Block = Block.new()
	Block.read(data, block)

	if block.revealCount + block.hideCount + block.footstepCount + block.changeCount ~= 0 then
		error("A withheld block carried a reveal, a hide, a footstep or a change record")
	end

	local records: { Record.Record } = {}
	for index: number = 1, block.recordCount do
		local record: Record.Record = Record.new()
		Record.read(data, block.records[index], record, self.limits)
		table.insert(records, record)
	end

	table.insert(client.seen.withheld, {
		sequence = block.sequence,
		tick = block.tick,
		size = buffer.len(data),
		looks = readLooks(data, block),
		records = records,
	})
end

--[[
    The packed bytes of a look or a held item, as a look entry carries them
--]]

function Reads.pack(self: Harness, list: "slot" | "held", values: Values): string
	local data: buffer = buffer.create(Constants.MAX_LOOK)
	local length: number = Fields.write(self.layout[list], values, data, 0)

	return buffer.readstring(data, 0, length)
end

-- The first of a list's entries that names a slot, or nil
function Reads.find(entries: { any }, slot: number): any
	for _, entry: any in entries do
		if entry.slot == slot then
			return entry
		end
	end

	return nil
end

-- How many of a list's entries name a slot
function Reads.count(entries: { { slot: number } }, slot: number): number
	local count: number = 0

	for _, entry: { slot: number } in entries do
		if entry.slot == slot then
			count += 1
		end
	end

	return count
end

-- Every record and look entry the withheld blocks a client read this run carried, in one list each
function Reads.withheld(client: Client): ({ Record.Record }, { Look })
	local records: { Record.Record } = {}
	local looks: { Look } = {}

	for _, block: Withheld in client.seen.withheld do
		table.move(block.records, 1, #block.records, #records + 1, records)
		table.move(block.looks, 1, #block.looks, #looks + 1, looks)
	end

	return records, looks
end

return Reads
