--[[
    The declared fields' compile step: each declaration checked against what
    its list allows and compiled into how its value packs, and each list's
    largest packing held to its bound
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Constants)
local State = require(script.Parent.Parent.Parent.Step.State)
local Types = require(script.Parent.Parent.Config.Types.Fields)

local BYTE_BITS: number = Constants.BYTE_BITS
local MAX_BITS: number = 32 -- A number field's widest, what one bit32 write holds

-- The keys a declaration may hold
local KEYS: { [string]: boolean } = {
	name = true,
	type = true,
	bits = true,
	min = true,
	max = true,
	count = true,
	kind = true,
	start = true,
	fields = true,
	optional = true,
}

local TYPES: { [string]: boolean } = { uint = true, int = true, bool = true, group = true }
local KINDS: { [string]: boolean } = { held = true, carried = true, dropped = true }

type Entry = Types.Entry
type List = Types.List
type Rules = Types.Rules
type Field = State.Field
type FieldType = "uint" | "int" | "bool" | "group"
type Kind = "held" | "carried" | "dropped"

local Compile = {}

-- Errors naming the declaration at path and what is wrong with it
local function refuse(path: string, problem: string): never
	error(`{path} {problem}`)
end

-- The fewest bits that hold every whole number from 0 to range
local function widthOf(range: number): number
	local width: number = 0

	while 2 ^ width <= range do
		width += 1
	end

	return width
end

-- A whole number of either sign
local function whole(value: unknown): boolean
	return type(value) == "number" and value % 1 == 0
end

-- The most bits one entry's packing fills
local function largest(entry: Entry): number
	local one: number = entry.width

	if entry.type == "group" then
		for _, inner: Entry in entry.fields do
			one += largest(inner)
		end
	end

	local bits: number = entry.count > 0 and entry.countWidth + entry.count * one or one

	return entry.optional and bits + 1 or bits
end

local compileEntries: (fields: { Field }, rules: Rules, path: string, top: boolean, index: number) -> ({ Entry }, number)

--[[
    Checks one declaration against what its list allows and compiles it,
    erroring on the first thing wrong with it, and gives the index the next
    declaration takes
--]]

local function compileEntry(field: Field, rules: Rules, path: string, top: boolean, index: number): (Entry, number)
	if type(field) ~= "table" then
		refuse(path, "is no declaration table")
	end

	-- Every key the game's table holds, beyond the ones Field names
	for key: string in field :: { [string]: unknown } do
		if not KEYS[key] then
			refuse(path, `holds {key}, which no declaration takes`)
		end
	end

	local name: string = field.name
	local fieldType: FieldType = field.type
	if type(name) ~= "string" or name == "" then
		refuse(path, "needs a name")
	elseif not TYPES[fieldType] then
		refuse(path, `({name}) needs a type of uint, int, bool or group`)
	end

	path = `{path} ({name})`

	-- A number packs as its distance above min, in the fewest bits that hold its range
	local min: number = 0
	local max: number = 1
	local width: number = 1

	if fieldType == "uint" or fieldType == "int" then
		local bits: number? = field.bits
		if bits == nil or not whole(bits) or bits < 1 or bits > MAX_BITS then
			refuse(path, `needs bits, a whole number from 1 to {MAX_BITS}`)
		end

		-- The checker can't see refuse end the call, so it still reads bits as possibly nil
		local low: number = fieldType == "int" and -2 ^ ((bits :: number) - 1) or 0
		local high: number = low + 2 ^ (bits :: number) - 1

		if field.min ~= nil then
			min = field.min
		else
			min = low
		end

		if field.max ~= nil then
			max = field.max
		else
			max = high
		end

		if not (whole(min) and whole(max) and low <= min and min <= max and max <= high) then
			refuse(path, `needs min and max whole, in order and inside {low} to {high}, the range its bits hold`)
		end

		width = widthOf(max - min)
	elseif field.bits ~= nil or field.min ~= nil or field.max ~= nil then
		refuse(path, `is a {fieldType}, which takes no bits, min or max`)
	elseif fieldType == "group" then
		width = 0
	end

	local count: number? = field.count
	local countWidth: number = 0
	if count ~= nil then
		if not whole(count) or count < 1 then
			refuse(path, "needs a count, a whole number from 1")
		end

		countWidth = widthOf(count)
	end

	local optional: boolean? = field.optional
	if optional ~= nil and type(optional) ~= "boolean" then
		refuse(path, "needs optional true or false")
	elseif optional and not rules.optionals then
		refuse(path, "is optional, which only a slot-table or held-item field may be")
	end

	local kind: Kind? = field.kind
	if top and rules.kinds then
		if kind == nil or not KINDS[kind] then
			refuse(path, "needs a kind of held, carried or dropped")
		elseif kind == "carried" and ((fieldType ~= "bool" and fieldType ~= "uint") or count ~= nil) then
			refuse(path, "is carried, so it must be one bool or one uint, which a carry merges")
		end
	elseif kind ~= nil then
		refuse(path, "holds a kind, which only a command field takes")
	end

	local start: (number | boolean)? = field.start
	if start ~= nil then
		if not rules.starts then
			refuse(path, "holds a start, which only a rule-state or server-set field takes")
		elseif fieldType == "group" or count ~= nil then
			refuse(path, "holds a start, which a group or a list takes none of")
		elseif fieldType == "bool" and type(start) ~= "boolean" then
			refuse(path, "needs a start of true or false")
		elseif
			fieldType ~= "bool" and not (type(start) == "number" and whole(start) and min <= start and start <= max)
		then
			refuse(path, `needs a start whole and inside {min} to {max}`)
		end
	end

	local entries: { Entry } = {}
	local after: number = index + 1
	if fieldType == "group" then
		if type(field.fields) ~= "table" or #field.fields == 0 then
			refuse(path, "is a group, so it needs fields, a list of at least one declaration")
		end

		entries, after = compileEntries(field.fields :: { Field }, rules, `{path}.fields`, false, index + 1)
	elseif field.fields ~= nil then
		refuse(path, `is a {fieldType}, which holds no fields`)
	end

	local entry: Entry = {
		name = name,
		index = index,
		type = fieldType,
		width = width,
		min = min,
		max = max,
		count = count or 0,
		countWidth = countWidth,
		optional = optional == true,
		kind = kind,
		start = start,
		fields = entries,
	}

	return entry, after
end

--[[
    Compiles a list of sibling declarations in order, refusing a name two
    of them share, and gives the index the next declaration takes
--]]

function compileEntries(fields: { Field }, rules: Rules, path: string, top: boolean, index: number): ({ Entry }, number)
	local entries: { Entry } = {}
	local names: { [string]: boolean } = {}

	for position: number = 1, #fields do
		local entry: Entry
		entry, index = compileEntry(fields[position], rules, `{path}[{position}]`, top, index)

		if names[entry.name] then
			refuse(`{path}[{position}]`, `reuses the name {entry.name}`)
		end

		names[entry.name] = true
		entries[position] = entry
	end

	return entries, index
end

--[[
    Compiles one of the game's declaration lists against what its rules
    allow, erroring on the first declaration that is wrong and on a largest
    packing past the list's bound, naming the list
--]]

function Compile.list(fields: { Field }, rules: Rules): List
	local path: string = `fields.{rules.key}`
	if type(fields) ~= "table" then
		refuse(path, "is no list of declarations")
	end

	local entries: { Entry }, after: number = compileEntries(fields, rules, path, true, 1)

	local bits: number = 0
	for _, entry: Entry in entries do
		bits += largest(entry)
	end

	local bytes: number = math.ceil(bits / BYTE_BITS)
	if bytes > rules.bound then
		refuse(path, `can fill {bytes} B at its largest, past the {rules.bound} B it may`)
	end

	return { name = path, entries = entries, bytes = bytes, last = after - 1 }
end

return Compile
