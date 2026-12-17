--[[
    The copy of each view the front keeps and a worker shadows: the changes
    a worker's result carries for each view it ran, written against its
    shadow and read into the front's copy
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Parent.Constants)
local Turn = require(script.Parent.Parent.Turn)
local Types = require(script.Parent.Parent.Config.Types.Wire)

local SLOTS: number = Constants.SLOTS
local U16_TOP: number = 2 ^ 16 - 1 -- The most a u16 count holds, and a u16 slot's mark for none
local NO_SLOT: number = U16_TOP

-- The flags a view's copy keeps, Turn's own
local SENT: number = Turn.SENT
local OWN: number = Turn.OWN
local WITHHELD: number = Turn.WITHHELD

-- A worker's result: its header, each turn's section, the changes to each view it ran, each watcher's answer and the
-- text of a turn that threw
local VIEW_BYTES: number = 9 -- id u32, own u16, withheld u8, facts u16, before the facts
local FACT_BYTES: number = 6 -- slot u16, marks u8, life u8, kind u8, withheld life u8
local CHANGE_BYTES: number = 4 -- tracked index u16, slot u16
local FACT_SENT: number = 2 ^ 0
local FACT_OWN: number = 2 ^ 1
local FACT_WITHHELD: number = 2 ^ 2

type Copy = Types.Copy
type Reader = Types.Reader
type View = Turn.View
type Withheld = Types.Withheld
type Writer = Types.Writer

local Copies = {}

-- A view's facts for a slot as its copy keeps them, each 0 where the mark it belongs to is clear
local function facts(view: View, slot: number): (number, number, number, number)
	local flags: number = buffer.readu16(view.flags, slot * 2)
	local marks: number, life: number, kind: number, held: number = 0, 0, 0, 0

	if bit32.btest(flags, SENT) then
		marks = FACT_SENT
		life = buffer.readu8(view.generations, slot)
		kind = buffer.readu8(view.kinds, slot)
	end

	if bit32.btest(flags, OWN) then
		marks += FACT_OWN
		life = buffer.readu8(view.generations, slot)
	end

	local withheld: Turn.Withheld? = view.withheld
	if withheld and bit32.btest(buffer.readu8(withheld.flags, slot), WITHHELD) then
		marks += FACT_WITHHELD
		held = buffer.readu8(withheld.lives, slot)
	end

	return marks, life, kind, held
end

-- A copy's facts for a slot, laid out as facts gives a view's
local function copyFacts(copy: Copy, slot: number): (number, number, number, number)
	local flags: number = buffer.readu16(copy.flags, slot * 2)
	local marks: number, held: number = 0, 0

	if bit32.btest(flags, SENT) then
		marks = FACT_SENT
	end

	if bit32.btest(flags, OWN) then
		marks += FACT_OWN
	end

	local withheld: Withheld? = copy.withheld
	if withheld and bit32.btest(buffer.readu8(withheld.flags, slot), WITHHELD) then
		marks += FACT_WITHHELD
		held = buffer.readu8(withheld.lives, slot)
	end

	return marks, buffer.readu8(copy.generations, slot), buffer.readu8(copy.kinds, slot), held
end

-- A copy's withheld set, empty
local function heldCopy(): Withheld
	return { flags = buffer.create(SLOTS), lives = buffer.create(SLOTS) }
end

-- Sets a copy's facts for a slot
local function keep(copy: Copy, slot: number, marks: number, life: number, kind: number, held: number)
	local flags: number = 0
	if bit32.btest(marks, FACT_SENT) then
		flags = SENT
	end

	if bit32.btest(marks, FACT_OWN) then
		flags += OWN
	end

	buffer.writeu16(copy.flags, slot * 2, flags)
	buffer.writeu8(copy.generations, slot, life)
	buffer.writeu8(copy.kinds, slot, kind)

	local withheld: Withheld? = copy.withheld
	if not withheld then
		if bit32.btest(marks, FACT_WITHHELD) then
			error(`A view's copy was given a withheld slot {slot} before its withheld set`)
		end

		return
	end

	local mark: number = 0
	if bit32.btest(marks, FACT_WITHHELD) then
		mark = WITHHELD
	end

	buffer.writeu8(withheld.flags, slot, mark)
	buffer.writeu8(withheld.lives, slot, held)
end

--[[
    An empty copy of a view, which the front keeps for each view a worker
    hosts and a worker keeps as its shadow of what the front holds
--]]

function Copies.copy(): Copy
	return {
		own = nil,
		tracked = {},
		flags = buffer.create(SLOTS * 2),
		generations = buffer.create(SLOTS),
		kinds = buffer.create(SLOTS),
		withheld = nil,
	}
end

-- Makes room for bytes more in a writer's buffer, keeping what it holds
local function room(writer: Writer, bytes: number)
	local data: buffer = writer.data
	local needed: number = writer.at + bytes
	if needed <= buffer.len(data) then
		return
	end

	local grown: buffer = buffer.create(math.max(needed, buffer.len(data) * 2))
	buffer.copy(grown, 0, data, 0, writer.at)
	writer.data = grown
end

--[[
    The changes to the copy of a view, keyed by its id, since shadow, the
    worker's own copy, was brought level with it: its own slot, whether it
    has a withheld set, the facts of each slot it tracked then or tracks
    now that differ, and each place of its tracked list that changed, with
    the list's length. Shadow is brought level as they are written
--]]

function Copies.view(writer: Writer, id: number, view: View, shadow: Copy)
	local old: { number } = shadow.tracked
	local new: { number } = view.tracked
	local oldCount: number = #old
	local newCount: number = #new
	room(writer, VIEW_BYTES + (oldCount + newCount) * FACT_BYTES + 4 + newCount * CHANGE_BYTES)

	if writer.views == 0 then
		writer.viewsStart = writer.at
	end

	local data: buffer = writer.data
	local start: number = writer.at
	local own: number? = view.own

	buffer.writeu32(data, start, id)
	if own == nil then
		buffer.writeu16(data, start + 4, NO_SLOT)
	else
		buffer.writeu16(data, start + 4, own)
	end

	if view.withheld then
		buffer.writeu8(data, start + 6, 1)
		if not shadow.withheld then
			shadow.withheld = heldCopy()
		end
	else
		buffer.writeu8(data, start + 6, 0)
	end

	-- Every slot tracked before or now, so a slot let go has its facts cleared
	local at: number = start + VIEW_BYTES
	local count: number = 0
	for index: number = 1, oldCount + newCount do
		local slot: number
		if index <= oldCount then
			slot = old[index]
		else
			slot = new[index - oldCount]
		end

		local marks: number, life: number, kind: number, held: number = facts(view, slot)
		local keptMarks: number, keptLife: number, keptKind: number, keptHeld: number = copyFacts(shadow, slot)
		if marks ~= keptMarks or life ~= keptLife or kind ~= keptKind or held ~= keptHeld then
			buffer.writeu16(data, at, slot)
			buffer.writeu8(data, at + 2, marks)
			buffer.writeu8(data, at + 3, life)
			buffer.writeu8(data, at + 4, kind)
			buffer.writeu8(data, at + 5, held)
			keep(shadow, slot, marks, life, kind, held)
			count += 1
			at += FACT_BYTES
		end
	end

	buffer.writeu16(data, start + 7, count)

	local changesAt: number = at + 2
	local changes: number = 0
	buffer.writeu16(data, at, newCount)
	at += 4

	for index: number = 1, newCount do
		local slot: number = new[index]
		if old[index] ~= slot then
			buffer.writeu16(data, at, index)
			buffer.writeu16(data, at + 2, slot)
			old[index] = slot
			changes += 1
			at += CHANGE_BYTES
		end
	end

	for index: number = newCount + 1, oldCount do
		old[index] = nil
	end

	buffer.writeu16(data, changesAt, changes)
	shadow.own = own
	writer.at = at
	writer.views += 1
end

--[[
    Brings a copy of the view nextView last moved to level with the view
    as its worker left it this run
--]]

function Copies.applyView(reader: Reader, copy: Copy)
	local data: buffer = reader.data
	local at: number = reader._viewAt
	local own: number = buffer.readu16(data, at + 4)

	if own == NO_SLOT then
		copy.own = nil
	else
		copy.own = own
	end

	if buffer.readu8(data, at + 6) ~= 0 and not copy.withheld then
		copy.withheld = heldCopy()
	end

	local count: number = buffer.readu16(data, at + 7)
	at += VIEW_BYTES
	for _ = 1, count do
		keep(
			copy,
			buffer.readu16(data, at),
			buffer.readu8(data, at + 2),
			buffer.readu8(data, at + 3),
			buffer.readu8(data, at + 4),
			buffer.readu8(data, at + 5)
		)
		at += FACT_BYTES
	end

	local tracked: { number } = copy.tracked
	local length: number = buffer.readu16(data, at)
	local changes: number = buffer.readu16(data, at + 2)
	at += 4
	for _ = 1, changes do
		tracked[buffer.readu16(data, at)] = buffer.readu16(data, at + 2)
		at += CHANGE_BYTES
	end

	for index: number = length + 1, #tracked do
		tracked[index] = nil
	end
end

return Copies
