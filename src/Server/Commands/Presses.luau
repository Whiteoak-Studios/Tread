--[[
    The presses a game's command field holds: how many presses a value of it
    holds, and a value of it set to hold none or copied into the table
    already there
--]]

--!strict
--!native
local Fields = require(script.Parent.Parent.Parent.Codec.Fields)
local State = require(script.Parent.Parent.Parent.Step.State)

type Entry = Fields.Entry
type Values = State.Values

local Presses = {}

-- The number nearest 0 that a number field's range holds, its value when it holds no press
local function rest(entry: Entry): number
	return math.clamp(0, entry.min, entry.max)
end

-- Whether one value of a field holds a press: true, a number off its rest, or a group with a press inside
local function active(entry: Entry, value: any): boolean
	local entryType: string = entry.type

	if entryType == "bool" then
		return value == true
	elseif entryType == "group" then
		for _, inner: Entry in entry.fields do
			if Presses.presses(inner, value[inner.name]) > 0 then
				return true
			end
		end

		return false
	end

	return value ~= rest(entry)
end

--[[
    The presses a field holds, such as the shots in a list of them: one for
    each element of a list, or one for a value
--]]

function Presses.presses(entry: Entry, value: any): number
	if entry.count > 0 then
		return #value
	elseif active(entry, value) then
		return 1
	end

	return 0
end

--[[
    A field set to hold no press, into the table already there for a list
    or a group
--]]

function Presses.neutral(entry: Entry, existing: any): any
	if entry.count > 0 then
		if type(existing) ~= "table" then
			return {}
		end

		table.clear(existing)

		return existing
	elseif entry.type == "bool" then
		return false
	elseif entry.type == "group" then
		local group: Values = existing
		if type(existing) ~= "table" then
			group = {}
		end

		for _, inner: Entry in entry.fields do
			group[inner.name] = Presses.neutral(inner, group[inner.name])
		end

		return group
	end

	return rest(entry)
end

--[[
    A copy of one of the game's values, a list or a group copied into the
    table already there
--]]

function Presses.copy(value: any, existing: any): any
	if type(value) ~= "table" then
		return value
	end

	local into: Values = existing
	if type(existing) ~= "table" then
		into = {}
	end

	for key: any, inner: any in value do
		into[key] = Presses.copy(inner, into[key])
	end

	for key: any in into do
		if value[key] == nil then
			into[key] = nil
		end
	end

	return into
end

return Presses
