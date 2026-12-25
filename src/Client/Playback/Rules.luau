--[[
    The live rules a clip's entries run through for each slot's track, as
    the interpolation applies them: its life, reveals, waiting hides,
    withholding, samples, a sleeper's falls and its look and held parts
--]]

--!strict
--!native
local Rules = {}

local Block = require(script.Parent.Parent.Parent.Codec.Block)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Fields = require(script.Parent.Parent.Parent.Codec.Fields)
local Interpolate = require(script.Parent.Parent.Interpolate)
local PlaybackTypes = require(script.Parent.Parent.Config.Types.Playback)
local Record = require(script.Parent.Parent.Parent.Codec.Record)
local State = require(script.Parent.Parent.Parent.Step.State)

local RECORD_BYTES: number = Constants.RECORD_BYTES
local WITHHELD_INTERVALS: number = 4 -- Relay intervals a withheld character goes unrefreshed before it is dropped
local GENERATIONS: number = Constants.GENERATIONS -- A generation wraps inside the record's bits beside the slot
local HALF_GENERATIONS: number = Constants.HALF_GENERATIONS

type Fall = PlaybackTypes.Fall
type Kind = Block.Kind
type Limits = PlaybackTypes.Limits
type Mark = PlaybackTypes.Mark
type Part = PlaybackTypes.Part
type Track = PlaybackTypes.Track
type Values = State.Values

-- What a sleeper's record is read into, so reading a clip makes a table only for the falls it keeps
local Moved: Record.Record = Record.new()

-- The signed difference a - b of two generations, the shorter way round their wrap
local function generationsAhead(a: number, b: number): number
	return (a - b + HALF_GENERATIONS) % GENERATIONS - HALF_GENERATIONS
end

-- Notes what a slot shows from a clip tick on, as its rules now hold it, the last note at that tick standing
local function mark(track: Track, at: number, after: boolean)
	local marks: { Mark } = track.marks
	local last: Mark? = marks[#marks]
	local note: Mark = {
		at = at,
		after = after,
		open = track.kind ~= nil,
		generation = track.life or 0,
		kind = track.kind or "Player",
		withheld = track.withheldAt ~= nil,
		first = track.first,
		falls = track.fallFirst,
	}

	if last and last.at == at and last.after == after then
		marks[#marks] = note
	else
		table.insert(marks, note)
	end
end
Rules.mark = mark

-- Forgets where a sleeper lay, so its next record lies where it puts it with no fall from before
local function forget(track: Track)
	track.place = nil
	track.fallFirst = #track.falls + 1
end
Rules.forget = forget

-- Ends a slot's stretch, its waiting hide, its withholding and its place
local function close(track: Track)
	track.kind = nil
	track.hide = nil
	track.withheldAt = nil
	forget(track)
end

--[[
    Closes a slot's stretch whose end came before a clip tick: a waiting
    hide once the render time reached its tick, or a withheld stretch no
    withheld record refreshed for 4 relay intervals, whichever came first
--]]

function Rules.settle(track: Track, tick: number)
	if track.kind == nil then
		return
	end

	local at: number? = nil
	local after: boolean = false
	if track.hide ~= nil and track.closing <= tick then
		at = track.closing
	end

	local last: number? = track.withheldAt
	if last ~= nil and tick > last + WITHHELD_INTERVALS then
		local drop: number = last + WITHHELD_INTERVALS

		if at == nil or drop < at then
			at = drop
			after = true
		end
	end

	if at ~= nil then
		close(track)
		mark(track, at, after)
	end
end

--[[
    Whether an entry naming a slot's generation applies to its life: the
    first names it, an older one is dropped, and a newer one ends the life
    drawn now and starts its own, with no reveal or hide of its own
--]]

function Rules.alive(track: Track, generation: number, tick: number): boolean
	local life: number? = track.life
	if life == nil then
		track.life = generation
		return true
	end

	local ahead: number = generationsAhead(generation, life)
	if ahead < 0 then
		return false
	elseif ahead > 0 then
		local open: boolean = track.kind ~= nil
		close(track)
		track.life = generation
		track.changed = nil

		if open then
			mark(track, tick, false)
		end
	end

	return true
end

-- Applies a reveal as the live rules do, opening a stretch, changing its kind or ending its withholding
function Rules.reveal(track: Track, kind: Kind, tick: number)
	local last: number? = track.changed
	if last ~= nil and tick <= last then
		return
	end

	track.changed = tick
	track.hide = nil

	local withheld: boolean = track.withheldAt ~= nil
	track.withheldAt = nil

	local open: Kind? = track.kind
	if open == kind then
		if withheld then
			mark(track, tick, false)
		end

		return
	elseif open == nil then
		track.first = #track.ticks + 1
	end

	track.kind = kind
	forget(track)
	mark(track, tick, false)
end

--[[
    Takes a sleeper's record lying at another place or yaw than the one
    before as a move, which falls from where an earlier fall puts it by
    then, or from where it lay, as the live rules draw it
--]]

local function move(track: Track, tick: number, record: buffer, limits: Limits)
	Record.read(record, 0, Moved, limits)

	local place: vector? = track.place
	local yaw: number = Moved.yaw
	if place == nil then
		track.place = Moved.position
		track.placeYaw = yaw

		return
	elseif place == Moved.position and track.placeYaw == yaw then
		return
	end

	local from: vector = place
	local fromYaw: number = track.placeYaw
	local falls: { Fall } = track.falls
	if #falls >= track.fallFirst then
		local fall: Fall = falls[#falls]
		from, fromYaw = Interpolate.fall(fall.from, fall.fromYaw, fall.to, fall.toYaw, fall.at, tick, track.gravity)
	end

	table.insert(falls, { at = tick, from = from, fromYaw = fromYaw, to = Moved.position, toYaw = yaw })
	track.place = Moved.position
	track.placeYaw = yaw
end

--[[
    Adds a record to an open stretch as its newest sample, from the clip
    tick its block arrived, dropping one no newer than its newest or past
    a waiting hide
--]]

local function push(track: Track, tick: number, arrived: number, data: buffer, offset: number, limits: Limits)
	if track.kind == nil then
		return
	end

	local hide: number? = track.hide
	local ticks: { number } = track.ticks
	local count: number = #ticks
	if hide ~= nil and tick > hide then
		return
	elseif count >= track.first and tick <= ticks[count] then
		return
	end

	local record: buffer = buffer.create(RECORD_BYTES)
	buffer.copy(record, 0, data, offset, RECORD_BYTES)
	table.insert(ticks, tick)
	table.insert(track.arrivals, arrived)
	table.insert(track.records, record)

	if track.kind == "Sleeper" then
		move(track, tick, record, limits)
	end
end
Rules.push = push

--[[
    Draws a record a withheld block carries as the live rules do: it opens
    a stretch for a slot not drawn, takes back a waiting hide, and keeps
    the slot withheld until a reveal or until its records stop
--]]

function Rules.withhold(track: Track, tick: number, data: buffer, offset: number, limits: Limits)
	local last: number? = track.changed
	if last ~= nil and tick < last then
		return
	end

	track.changed = tick
	track.hide = nil

	local newest: number? = track.withheldAt
	if newest == nil or tick > newest then
		track.withheldAt = tick
	end

	local opened: boolean = track.kind == nil
	if opened then
		track.kind = "Player"
		track.first = #track.ticks + 1
		forget(track)
	end

	if opened or newest == nil then
		mark(track, tick, false)
	end

	push(track, tick, tick, data, offset, limits)
end

--[[
    Keeps a look or held part of a life from the clip tick its block
    arrived, unpacked once against the declarations, a held part of 0 B
    holding nothing, and errors on one its declarations refuse
--]]

function Rules.part(
	parts: { Part },
	ticks: { number },
	list: Fields.List,
	generation: number,
	tick: number,
	data: buffer,
	at: number,
	length: number,
	held: boolean
)
	local values: Values? = nil
	if length > 0 then
		local into: Values = {}
		local failed: number? = Fields.read(list, data, at, length, into)
		if failed then
			error(`client:play's clip carries a look entry its declarations refuse at field {failed}`, 0)
		end

		values = into
	elseif not held then
		values = {}
	end

	table.insert(parts, { at = tick, generation = generation, values = values })
	table.insert(ticks, tick)
end

return Rules
