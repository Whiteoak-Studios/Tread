--[[
    The bytes the shared table's hash is taken over: each value's tag and
    contents, little-endian, a table's keys and values in sorted key order
--]]

--!strict
local Walk = require(script.Parent.Walk)

-- The hash's walk writes each value as its tag, then its contents, little-endian
local TAGS: { [string]: number } = { boolean = 1, number = 2, string = 3, Vector3 = 4, Instance = 5, table = 6 }
local END_TAG: number = 7 -- Closes a table's keys and values
local TAG_FORMAT: string = "<B"
local BOOLEAN_FORMAT: string = "<BB" -- 1 or 0
local NUMBER_FORMAT: string = "<Bd" -- The number's exact 8 bytes
local TEXT_FORMAT: string = "<Bs4" -- A u32 length, then the bytes: a string's, or an Instance's full name
local VECTOR_FORMAT: string = "<Bddd" -- Each component's 8 bytes

local Encode = {}

--[[
    Writes a value's bytes for the hash: its tag, then a boolean's byte, a
    number's 8 bytes, a string's or an Instance's full name's length and
    bytes, a Vector3's components, or a table's keys and values in sorted
    key order and the end tag. A function is each realm's own, so a key
    holding one is left out
--]]

function Encode.value(value: any, path: string, into: { string })
	local kind: string = typeof(value)
	local tag: number? = TAGS[kind]
	if tag == nil then
		error(`Config.hash can't hash {path}, which is a {kind}`, 0)
	end

	if kind == "boolean" then
		table.insert(into, string.pack(BOOLEAN_FORMAT, tag, value and 1 or 0))
	elseif kind == "number" then
		table.insert(into, string.pack(NUMBER_FORMAT, tag, value))
	elseif kind == "string" then
		table.insert(into, string.pack(TEXT_FORMAT, tag, value))
	elseif kind == "Vector3" then
		table.insert(into, string.pack(VECTOR_FORMAT, tag, value.X, value.Y, value.Z))
	elseif kind == "Instance" then
		table.insert(into, string.pack(TEXT_FORMAT, tag, value:GetFullName()))
	else
		table.insert(into, string.pack(TAG_FORMAT, tag))

		for _, key: any in Walk.sortedKeys(value) do
			local inner: any = value[key]
			if type(inner) == "function" then
				continue
			elseif type(key) ~= "number" and type(key) ~= "string" then
				error(`Config.hash can't hash a key of {path}, which is a {typeof(key)}`, 0)
			end

			Encode.value(key, path, into)
			Encode.value(inner, Walk.join(path, key), into)
		end

		table.insert(into, string.pack(TAG_FORMAT, END_TAG))
	end
end

return Encode
