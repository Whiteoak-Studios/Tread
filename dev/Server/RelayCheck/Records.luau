--[[
    A copy's record of a run and how the check reads two apart: each list
    added to by name, the mismatches kept, where two strings or two maps
    differ, and the queries each copy answers after a run
--]]

--!strict
local ServerScriptService = game:GetService("ServerScriptService")

local LISTED: number = require(ServerScriptService.Server.Config.RelayCheck).listed

local Types = require(ServerScriptService.Server.Config.Types.RelayCheck)

type Key = Types.Key
type Record = Types.Record
type Side = Types.Side
type Summary = Types.Summary

local Records = {}

-- A record of a run with nothing in it yet
function Records.record(): Record
	return { blocks = {}, withheld = {}, asks = {}, frames = {}, queries = {} }
end

-- An entry at the end of a name's list, the list made where there is none yet
function Records.append(lists: { [string]: { string } }, name: string, entry: string)
	local list: { string } = lists[name] or {}
	lists[name] = list
	table.insert(list, entry)
end

-- The byte offset two strings first differ at, the shorter's length when one starts the other
local function firstDiffering(a: string, b: string): number
	for index: number = 1, math.min(#a, #b) do
		if string.byte(a, index) ~= string.byte(b, index) then
			return index - 1
		end
	end

	return math.min(#a, #b)
end

-- The byte at an offset of a string, or end past its last
local function byteAt(data: string, offset: number): string
	local value: number? = string.byte(data, offset + 1)
	if value == nil then
		return "end"
	end

	return `{value}`
end

-- A mismatch kept for the summary while fewer than LISTED are, and counted either way
function Records.keep(summary: Summary, message: string)
	summary.found += 1
	if #summary.mismatches < LISTED then
		table.insert(summary.mismatches, message)
	end
end

-- Why two strings differ, from where they first differ, or nil when they match
function Records.differ(what: string, serial: string, workers: string): string?
	if serial == workers then
		return nil
	end

	local offset: number = firstDiffering(serial, workers)
	local bytes: string = `{byteAt(serial, offset)} serially, {byteAt(workers, offset)} on the workers`

	return `{what} first differs at byte {offset} of {#serial} and {#workers} B, {bytes}`
end

-- Every name either map holds, sorted, so a report walks them in one order
function Records.namesOf(serial: { [string]: any }, workers: { [string]: any }): { string }
	local names: { string } = {}
	for name: string in serial do
		table.insert(names, name)
	end

	for name: string in workers do
		if serial[name] == nil then
			table.insert(names, name)
		end
	end

	table.sort(names)

	return names
end

-- A list's entries sorted, in a list of their own
function Records.sorted(list: { string }): { string }
	local copy: { string } = table.clone(list)
	table.sort(copy)

	return copy
end

--[[
    The names of keys, sorted: a relay walks its views by key, and Luau's
    collector marks a removed key's entry dead, so a key that leaves and
    rejoins comes back at a place that differs from one relay to another
--]]

local function label(names: { [Key]: string }, keys: { Key }): string
	local listed: { string } = {}
	for index: number, key: Key in keys do
		listed[index] = names[key] or "?"
	end

	table.sort(listed)

	return table.concat(listed, ",")
end

--[[
    Every query both copies answer after a run, kept in the copy's record:
    its counts, and each key's keyframe and whether it is sent each slot,
    and who is sent each slot, up to the highest slot taken
--]]

function Records.query(side: Side, everyone: { Key }, names: { [Key]: string }, top: number)
	local relay: any = side.copy.Relay
	local queries: { [string]: string } = side.record.queries

	local sent: number, cut: number, visited: number, rest: number = relay.counts()
	queries.counts = `{sent} {cut} {visited} {rest}`

	for _, key: Key in everyone do
		local name: string = names[key]
		queries[`keyframe of {name}`] = buffer.tostring(relay.keyframe(key))

		local bits: { string } = table.create(top + 1, "0")
		for slot: number = 0, top do
			if relay.isSent(key, slot) then
				bits[slot + 1] = "1"
			end
		end

		queries[`isSent of {name} by slot`] = table.concat(bits)
	end

	for slot: number = 0, top do
		queries[`viewersOf slot {slot}`] = label(names, relay.viewersOf(slot))
	end
end

return Records
