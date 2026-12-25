--[[
    The game's declared fields: the declarations checked and compiled into
    the layout each block of game fields packs against, their hash, and a
    table of values by name packed to and from its bytes
--]]

--!strict
--!native
local Bits = require(script.Parent.Bits)
local Compile = require(script.Compile)
local Constants = require(script.Parent.Parent.Constants)
local Hash = require(script.Parent.Hash)
local State = require(script.Parent.Parent.Step.State)
local Types = require(script.Parent.Config.Types.Fields)

local BYTE_BITS: number = Constants.BYTE_BITS
local FLAG_BITS: number = 1 -- What a bool packs into, and an optional's presence bit

type Rules = Types.Rules
type Values = State.Values
type Value = number | boolean | Values -- One value a field reads to: a number, a bool or a group's table by name

export type Entry = Types.Entry
export type List = Types.List
export type Layout = Types.Layout

local COMMAND: Rules = {
	key = "command",
	bound = Constants.MAX_COMMAND_FIELDS,
	kinds = true,
	starts = false,
	optionals = false,
}

local RULE_STATE: Rules = {
	key = "rules",
	bound = Constants.MAX_RULE_STATE,
	kinds = false,
	starts = true,
	optionals = false,
}

local SERVER_SET: Rules = {
	key = "server",
	bound = Constants.MAX_SERVER_SET,
	kinds = false,
	starts = true,
	optionals = false,
}

local SLOT_TABLE: Rules = {
	key = "slot",
	bound = Constants.MAX_LOOK,
	kinds = false,
	starts = false,
	optionals = true,
}

local HELD_ITEM: Rules = {
	key = "held",
	bound = Constants.MAX_HELD,
	kinds = false,
	starts = false,
	optionals = true,
}

-- One writer and one reader every packing aims again, so none makes a table
local Writer: Bits.Cursor = Bits.writer(buffer.create(0), 0, 0)
local Reader: Bits.Cursor = Bits.reader(buffer.create(0), 0, 0)

local Fields = {}

--[[
    Checks the game's five declaration lists and compiles each, erroring on
    the first declaration that is wrong, naming it, and on the first list
    whose largest packing passes its bound, naming the list
--]]

function Fields.compile(declarations: State.Fields): Layout
	if type(declarations) ~= "table" then
		error("fields is no table of the five declaration lists")
	end

	return {
		command = Compile.list(declarations.command, COMMAND),
		rules = Compile.list(declarations.rules, RULE_STATE),
		server = Compile.list(declarations.server, SERVER_SET),
		slot = Compile.list(declarations.slot, SLOT_TABLE),
		held = Compile.list(declarations.held, HELD_ITEM),
	}
end

-- Appends each entry's declaration to the text the hash runs over, every part in a fixed order
local function describe(entries: { Entry }, parts: { string })
	for _, entry: Entry in entries do
		local declared: string = `{entry.type},{entry.min},{entry.max},{entry.count},{entry.optional}`
		table.insert(parts, `{#entry.name}:{entry.name},{declared},{entry.kind},{entry.start}[`)
		describe(entry.fields, parts)
		table.insert(parts, "]")
	end
end

--[[
    The 32-bit FNV-1a hash of the declarations a layout was compiled from,
    which a keyframe carries beside CODEC_VERSION, so a recording names the
    declarations its bytes were packed with
--]]

function Fields.hash(layout: Layout): number
	local parts: { string } = {}
	for _, list: List in { layout.command, layout.rules, layout.server, layout.slot, layout.held } do
		table.insert(parts, `{list.name}[`)
		describe(list.entries, parts)
		table.insert(parts, "]")
	end

	return Hash.text(table.concat(parts))
end

-- Errors naming the list, the entry's index and name, and the value its declaration doesn't hold
local function refuseValue(list: List, entry: Entry, value: unknown): never
	error(`{list.name} field {entry.index} ({entry.name}) can't pack {value}, which its declaration doesn't hold`)
end

--[[
    A value to pack is any as a game's Values hold it, of whatever kind its
    entry declares. The checks refuse one its declaration doesn't hold, and
    the checker can't see refuseValue end the call, so typing it would take
    a cast at each use
--]]

local writeEntry: (list: List, entry: Entry, value: any) -> ()

-- Packs one value of an entry, a list's element or the whole of a single one
local function writeValue(list: List, entry: Entry, value: any)
	local entryType: string = entry.type

	if entryType == "group" then
		if type(value) ~= "table" then
			refuseValue(list, entry, value)
		end

		for _, inner: Entry in entry.fields do
			writeEntry(list, inner, value[inner.name])
		end
	elseif entryType == "bool" then
		if type(value) ~= "boolean" then
			refuseValue(list, entry, value)
		end

		Bits.write(Writer, value and 1 or 0, FLAG_BITS)
	else
		if not (type(value) == "number" and value % 1 == 0 and value >= entry.min and value <= entry.max) then
			refuseValue(list, entry, value)
		end

		Bits.write(Writer, value - entry.min, entry.width)
	end
end

-- Packs an entry's presence bit when it is optional, then its value, or a list's length and each element
function writeEntry(list: List, entry: Entry, value: any)
	if entry.optional then
		Bits.write(Writer, value ~= nil and 1 or 0, FLAG_BITS)

		if value == nil then
			return
		end
	end

	if entry.count == 0 then
		writeValue(list, entry, value)

		return
	end

	if not (type(value) == "table" and #value <= entry.count) then
		refuseValue(list, entry, value)
	end

	Bits.write(Writer, #value, entry.countWidth)

	for position: number = 1, #value do
		writeValue(list, entry, value[position])
	end
end

--[[
    Packs values, a table of the list's fields by name, into data from
    offset, and gives the bytes it filled. It errors naming the index of the
    first field whose value its declaration doesn't hold, and on a buffer
    without room from offset for the list's largest packing
--]]

function Fields.write(list: List, values: Values, data: buffer, offset: number): number
	Bits.writer(data, offset, list.bytes, Writer)

	for _, entry: Entry in list.entries do
		writeEntry(list, entry, values[entry.name])
	end

	return Bits.bytes(Writer)
end

local readEntry: (entry: Entry, into: Values) -> number?

--[[
    Reads one value of an entry, a group into existing when that is already
    a table, and gives it, or nil and the entry's index when it runs past
    the bytes or outside its range. existing is any, whatever the game's
    table already holds there
--]]

local function readValue(entry: Entry, existing: any): (Value?, number?)
	local entryType: string = entry.type

	if entryType == "group" then
		local group: Values = existing
		if type(existing) ~= "table" then
			group = {}
		end

		for _, inner: Entry in entry.fields do
			local failed: number? = readEntry(inner, group)
			if failed then
				return nil, failed
			end
		end

		return group, nil
	end

	local raw: number? = Bits.read(Reader, entry.width)
	if raw == nil or raw + entry.min > entry.max then
		return nil, entry.index
	elseif entryType == "bool" then
		return raw == 1, nil
	end

	return raw + entry.min, nil
end

-- Reads an entry's value into into by its name, giving nil, or the index of the first field that failed
function readEntry(entry: Entry, into: Values): number?
	local name: string = entry.name

	if entry.optional then
		local present: number? = Bits.read(Reader, FLAG_BITS)
		if present == nil then
			return entry.index
		elseif present == 0 then
			into[name] = nil

			return nil
		end
	end

	if entry.count == 0 then
		local value: Value?, failed: number? = readValue(entry, into[name])
		if failed then
			return failed
		end

		into[name] = value

		return nil
	end

	local length: number? = Bits.read(Reader, entry.countWidth)
	if length == nil or length > entry.count then
		return entry.index
	end

	local list: { Value? } = into[name] -- Optional, since a shorter list clears the tail with nil
	if type(list) ~= "table" then
		list = {}
		into[name] = list
	end

	for position: number = 1, length do
		local value: Value?, failed: number? = readValue(entry, list[position])
		if failed then
			return failed
		end

		list[position] = value
	end

	-- A list shorter than the one it reuses loses its tail
	for position: number = #list, length + 1, -1 do
		list[position] = nil
	end

	return nil
end

--[[
    Unpacks the length bytes of data from offset into into, by name, a
    nested group or list into the table already there, and gives nil. When
    the bytes don't hold the list it gives the index of the first field that
    failed: a value outside its range, a list past its count or bytes that
    run out, or one past the last field's when bytes are left over or the
    padding isn't 0. into is left part written then
--]]

function Fields.read(list: List, data: buffer, offset: number, length: number, into: Values): number?
	if not (offset >= 0 and length >= 0 and offset + length <= buffer.len(data)) then
		error(`{list.name}: {length} B from byte {offset} pass the end of a {buffer.len(data)} B buffer`)
	elseif length > list.bytes then
		return list.last + 1
	end

	Bits.reader(data, offset, length, Reader)

	for _, entry: Entry in list.entries do
		local failed: number? = readEntry(entry, into)
		if failed then
			return failed
		end
	end

	-- What is left is the padding to a whole byte, and it is 0, so a set of values has one packing only
	local left: number = Reader.bits - Reader.bit
	if left >= BYTE_BITS or Bits.read(Reader, left) ~= 0 then
		return list.last + 1
	end

	return nil
end

return Fields
