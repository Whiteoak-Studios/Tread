--[[
    A clip's entries read into each slot's track: the keyframe's characters,
    each relay and withheld block at the clip tick it arrived, a hide's wait,
    and each track's samples packed once every block is read
--]]

--!strict
--!native
local Blocks = {}

local Block = require(script.Parent.Parent.Parent.Codec.Block)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Fields = require(script.Parent.Parent.Parent.Codec.Fields)
local Keyframe = require(script.Parent.Parent.Parent.Codec.Keyframe)
local PlaybackTypes = require(script.Parent.Parent.Config.Types.Playback)
local Record = require(script.Parent.Parent.Parent.Codec.Record)
local Rules = require(script.Parent.Rules)

local RECORD_BYTES: number = Constants.RECORD_BYTES
local PAST_BYTES: number = Constants.PAST_BYTES -- A reveal's past record, its age before its whole record
local TAP_BLOCK_BYTES: number = Constants.TAP_BLOCK_BYTES -- A tap frame's block, which may pass a relay block's 896 B
local TICK_BYTES: number = 8 -- Each sample's relay tick, an f64, as the interpolation's ring keeps it

type Footstep = Block.Footstep
type Layout = Fields.Layout
type Self = PlaybackTypes.Playback
type Track = PlaybackTypes.Track

-- What each block is read into, so reading a clip makes a table only for what it keeps
local Read: Block.Block = Block.new()

-- A slot's track, made the first time the clip names the slot
function Blocks._track(self: Self, slot: number): Track
	local track: Track? = self._tracked[slot]
	if track then
		return track
	end

	local made: Track = {
		slot = slot,
		marks = {},
		ticks = {},
		arrivals = {},
		records = {},
		sampleTicks = buffer.create(0),
		sampleRecords = buffer.create(0),
		falls = {},
		looks = {},
		lookTicks = {},
		helds = {},
		heldTicks = {},
		life = nil,
		kind = nil,
		changed = nil,
		hide = nil,
		closing = math.huge,
		withheldAt = nil,
		first = 1,
		fallFirst = 1,
		place = nil,
		placeYaw = 0,
		gravity = self._gravity,
	}

	self._tracked[slot] = made
	table.insert(self._tracks, made)

	return made
end

-- A slot's track for an entry naming its generation at a clip tick, settled up to it, or nil for an older life's
function Blocks._enter(self: Self, slot: number, generation: number, tick: number): Track?
	local track: Track = self:_track(slot)
	Rules.settle(track, tick)

	if not Rules.alive(track, generation, tick) then
		return nil
	end

	return track
end

--[[
    Opens every character the keyframe holds at its tick, withheld ones
    marked, each with its newest record as its first sample and its look
    and held item, and keeps the view's own character's look and held item
--]]

function Blocks._key(self: Self, keyframe: Keyframe.Keyframe)
	local start: number = keyframe.tick

	for _, character: Keyframe.Character in keyframe.characters do
		local slot: number, generation: number = Record.split(buffer.readu16(character.record, 0))
		local track: Track? = self:_enter(slot, generation, start)

		if track then
			track.kind = character.kind
			track.changed = start
			track.hide = nil
			track.first = #track.ticks + 1
			Rules.forget(track)

			if character.withheld then
				track.withheldAt = start
			end

			Rules.mark(track, start, false)
			Rules.push(track, start, start, character.record, 0, self._limits)
			self:_wear(track, generation, start, character.look, character.held)
		end
	end

	local own: Keyframe.Own? = keyframe.own
	if own then
		local slot: number, generation: number = Record.split(own.id)
		local track: Track? = self:_enter(slot, generation, start)

		if track then
			self:_wear(track, generation, start, own.look, own.held)
		end
	end
end

-- Keeps a keyframe character's look and held item as parts of its life, each one set for it
function Blocks._wear(self: Self, track: Track, generation: number, tick: number, look: buffer, held: buffer)
	local layout: Layout = self._settings.layout

	if buffer.len(look) > 0 then
		Rules.part(track.looks, track.lookTicks, layout.slot, generation, tick, look, 0, buffer.len(look), false)
	end

	if buffer.len(held) > 0 then
		Rules.part(track.helds, track.heldTicks, layout.held, generation, tick, held, 0, buffer.len(held), true)
	end
end

-- Keeps the parts of a block's look entries, each for the life it names
function Blocks._looks(self: Self, tick: number)
	local layout: Layout = self._settings.layout

	for index: number = 1, Read.lookCount do
		local look: Block.Look = Read.looks[index]
		local track: Track? = self:_enter(look.slot, look.generation, tick)

		if track then
			local generation: number = look.generation

			if look.look then
				local data: buffer, at: number, length: number = look.lookData, look.lookAt, look.lookLength
				Rules.part(track.looks, track.lookTicks, layout.slot, generation, tick, data, at, length, false)
			end

			if look.held then
				local data: buffer, at: number, length: number = look.heldData, look.heldAt, look.heldLength
				Rules.part(track.helds, track.heldTicks, layout.held, generation, tick, data, at, length, true)
			end
		end
	end
end

--[[
    Runs one of the target's relay blocks through the live rules at the
    clip tick it arrived: its hides, looks, reveals with their past
    records, records and footstep entries in that order, as the
    interpolation applies them. It errors on a change record, which a tap
    block carries as its whole record
--]]

function Blocks._relay(self: Self, data: buffer, tick: number, frame: number)
	Block.read(data, Read, TAP_BLOCK_BYTES)
	if Read.changeCount ~= 0 then
		error(`client:play's frame {frame} carries change records, which a tap block carries whole`, 0)
	end

	for index: number = 1, Read.hideCount do
		local hide: Block.Hide = Read.hides[index]
		local track: Track? = self:_enter(hide.slot, hide.generation, tick)

		if track then
			self:_hide(track, tick)
		end
	end

	self:_looks(tick)

	for index: number = 1, Read.revealCount do
		local entry: Block.Reveal = Read.reveals[index]
		local track: Track? = self:_enter(entry.slot, entry.generation, tick)

		if track then
			Rules.reveal(track, entry.kind, tick)

			-- Its past, oldest first, arrived with it, so a render draws from it only from this clip tick on
			local past: buffer? = Read.pastData
			local count: number? = entry.pastCount
			local at: number? = entry.pastAt
			if past and count and at then
				for back: number = 0, count - 1 do
					local offset: number = at + back * PAST_BYTES
					Rules.push(track, tick - buffer.readu8(past, offset), tick, past, offset + 1, self._limits)
				end
			end
		end
	end

	local records: buffer = Read.recordData
	for index: number = 1, Read.recordCount do
		local offset: number = Read.records[index]
		local slot: number, generation: number = Record.split(buffer.readu16(records, offset))
		local track: Track? = self:_enter(slot, generation, tick)

		if track then
			Rules.push(track, tick, tick, records, offset, self._limits)
		end
	end

	for index: number = 1, Read.footstepCount do
		local step: Footstep = { at = vector.zero, kind = "Walk", material = Enum.Material.Air }
		Block.readFootstep(Read.footstepData, Read.footsteps[index], step)

		table.insert(self._steps, step)
		table.insert(self._stepTicks, tick)
	end
end

--[[
    Runs one withheld block through the live rules at the clip tick it
    arrived: its looks, then each record a stretch that stays withheld while
    its records keep coming. It errors on one with a reveal, hide, footstep
    entry or change record, which no withheld block carries
--]]

function Blocks._withheld(self: Self, data: buffer, tick: number, index: number)
	Block.read(data, Read, TAP_BLOCK_BYTES)
	if Read.revealCount ~= 0 or Read.hideCount ~= 0 or Read.footstepCount ~= 0 then
		local carried: string = `client:play's withheld frame {index} carries reveal, hide or footstep entries`
		error(`{carried}, which no withheld block does`, 0)
	elseif Read.changeCount ~= 0 then
		error(`client:play's withheld frame {index} carries change records, which no withheld block does`, 0)
	end

	self:_looks(tick)

	local records: buffer = Read.recordData
	for entry: number = 1, Read.recordCount do
		local offset: number = Read.records[entry]
		local slot: number, generation: number = Record.split(buffer.readu16(records, offset))
		local track: Track? = self:_enter(slot, generation, tick)

		if track then
			Rules.withhold(track, tick, records, offset, self._limits)
		end
	end
end

--[[
    Applies a hide as the live rules do: a newer one than the life's last
    reveal or hide waits, and closes the stretch at the first clip tick
    whose render time reaches the hide's tick
--]]

function Blocks._hide(self: Self, track: Track, tick: number)
	local last: number? = track.changed
	if last ~= nil and tick <= last then
		return
	end

	track.changed = tick

	if track.kind == nil or track.hide ~= nil then
		return
	end

	track.hide = tick
	track.closing = self:_reach(tick)
end

-- Packs a track's samples into the buffers the interpolation's sample reads, once every block has been read
function Blocks._pack(self: Self, track: Track)
	local count: number = #track.ticks
	local ticks: buffer = buffer.create(count * TICK_BYTES)
	local records: buffer = buffer.create(count * RECORD_BYTES)

	for index: number = 1, count do
		buffer.writef64(ticks, (index - 1) * TICK_BYTES, track.ticks[index])
		buffer.copy(records, (index - 1) * RECORD_BYTES, track.records[index])
	end

	track.sampleTicks = ticks
	track.sampleRecords = records
	track.records = {}
end

return Blocks
