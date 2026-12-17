--[[
    The small helpers the rig pool's files share over its rigs: a slot
    checked as a slot, a rig dropped from a list, and a rig's kicks and
    head offset taken off
--]]

--!strict
local Constants = require(script.Parent.Parent.Parent.Constants)
local Types = require(script.Parent.Parent.Config.Types.Rigs)

local SLOTS: number = Constants.SLOTS

type Entry = Types.Entry

local Entries = {}

-- Errors naming a value that is no slot, from the caller of the member named
function Entries.checkSlot(slot: number, member: string)
	if type(slot) ~= "number" or slot % 1 ~= 0 or slot < 0 or slot >= SLOTS then
		error(`Rigs.{member} takes a slot from 0 to {SLOTS - 1}, not {slot}`, 3)
	end
end

-- Removes an entry from a list, wherever it sits
function Entries.forget(list: { Entry }, entry: Entry)
	local index: number? = table.find(list, entry)
	if index then
		table.remove(list, index)
	end
end

-- Takes every kick and the head offset off a rig, as a body or a pooled rig holds none
function Entries.settle(entry: Entry)
	table.clear(entry.kicks)
	entry.headYaw = 0
	entry.headPitch = 0
end

return Entries
