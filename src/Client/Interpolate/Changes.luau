--[[
    The records of the last 32 relay ticks each change record is rebuilt
    against, and one block's change records rebuilt against them as whole
    records, filed as baselines in turn
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Codec.Block)
local Change = require(script.Parent.Parent.Parent.Codec.Change)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Store = require(script.Parent.Store)

local RECORD_BYTES: number = Constants.RECORD_BYTES
local DEPTH: number = Constants.CHANGE_DEPTH -- Relay ticks of records the baselines keep a slot
local BASE_AT: number = Constants.CHANGE_BASE_AT -- A change record's base, after its slot and generation

local Read: Block.Block = Store.read
local Baselines: Change.Store = Change.store()

local Changes = {}

--[[
    Files a block's whole records at its tick as baselines, then rebuilds
    each change record into the rebuilt buffer against the baseline its base
    names, filed at the tick too. A change is dropped when its baseline isn't
    kept or is older than the newest spectate start or end, so it is never
    rebuilt against the view before's. Gives how many it rebuilt and
    whether it dropped none
--]]

function Changes.rebuild(tick: number): (number, boolean)
	-- A block a store's depth older than the newest would write over newer baselines, so it files none
	local filing: boolean = Store.newest - tick < DEPTH
	local since: number = Store.since or -math.huge

	if filing then
		for index: number = 1, Read.recordCount do
			Change.keep(Baselines, tick, Read.recordData, Read.records[index])
		end
	end

	local data: buffer = Read.changeData
	local rebuilt: buffer = Store.rebuilt
	local count: number = 0
	local complete: boolean = true

	for index: number = 1, Read.changeCount do
		local at: number = Read.changeOffsets[index]
		local from: number = tick - buffer.readu8(data, at + BASE_AT)
		local baseline: buffer?, baselineAt: number = Change.find(Baselines, buffer.readu16(data, at), from)

		if baseline == nil or from < since then
			complete = false
			continue
		end

		local into: number = count * RECORD_BYTES
		Change.read(data, at, baseline, baselineAt, rebuilt, into)
		count += 1

		if filing then
			Change.keep(Baselines, tick, rebuilt, into)
		end
	end

	return count, complete
end

return Changes
