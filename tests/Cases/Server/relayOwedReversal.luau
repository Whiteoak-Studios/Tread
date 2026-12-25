--[[
    Losing an accepted reveal or hide leaves it owed. A later turn
    that tried the opposite must not erase the debt, even if the budget
    left no room for the replacement. No recipient sends a receipt.
--]]

--!strict
local Lockstep = require("../../Fixtures/Server/Lockstep")

local TEAM: number = 7
local TIMEOUT: number = 60
local FULL: number = 1000000000

local function trial(lostReveal: boolean, noRoom: boolean, cancel: boolean, workers: boolean)
	local side: Lockstep.Side = Lockstep.side(if workers then { workers = 2, timeout = TIMEOUT } else nil)
	local rig = side.rig
	local target: any = side.characters.Hidden
	local slot: number = target._slot
	local relay: any = rig:require(rig.tread.Server.Relay)
	local store: any = rig:require(if workers then rig.tread.Server.Relay.Store else rig.tread.Server.Relay.Turn.Store)
	local block: any = rig:require(rig.tread.Codec.Block)
	local record: any = rig:require(rig.tread.Codec.Record)
	local label: string = (if lostReveal then "lost reveal" else "lost hide")
		.. (if noRoom then " without room" else " with room")

	local function accepted(wanted: boolean)
		local first: number = #side.blocks + 1
		Lockstep.beat(side, 1)
		if workers then
			side.pool:deliver()
			Lockstep.beat(side, 0)
		end
		local hides: number, reveals: number, full: number = 0, 0, 0
		for index: number = first, #side.blocks do
			local bytes: buffer = buffer.fromstring(side.blocks[index])
			local read: any = block.new()
			block.read(bytes, read)
			for at: number = 1, read.revealCount do
				if read.reveals[at].slot == slot then
					reveals += 1
				end
			end
			for at: number = 1, read.hideCount do
				if read.hides[at].slot == slot then
					hides += 1
				end
			end
			for at: number = 1, read.recordCount do
				if record.split(buffer.readu16(bytes, read.records[at])) == slot then
					full += 1
				end
			end
		end
		assert(relay.isSent(side.keys.Client, slot) == wanted, label)
		if wanted then
			assert(reveals == 1 and full == 1 and hides == 0, label)
		else
			assert(hides == 1 and reveals == 0 and full == 0, label)
		end
	end

	side.characters.Client:setTeam(TEAM)
	target:setTeam(TEAM)
	accepted(true)
	if not lostReveal then
		target:setTeam(nil)
		accepted(false)
	end

	-- The viewer loses the last accepted transition. Request the opposite next.
	target:setTeam(if lostReveal then nil else TEAM)
	local before: number = #side.blocks
	local traffic: any = store.ports.traffic
	if noRoom then
		store.ports.traffic = function (): number
			return FULL
		end
	end
	Lockstep.beat(side, 1)
	store.ports.traffic = traffic
	if cancel then
		side.server:occlusionChanged(nil, nil)
	end
	if workers then
		side.pool:deliver()
		Lockstep.beat(side, 0)
	end
	assert(#side.blocks == before, label)
	if cancel then
		assert(side.server:stats().relayDropped == 1, label)
	end

	-- Revert to the last accepted permission before any clean turn.
	target:setTeam(if lostReveal then TEAM else nil)
	accepted(lostReveal)
	accepted(lostReveal)
	assert(#rig:reported("stage") == 0, label)
end

return function (): (boolean, string | nil)
	local failures: { string } = {}
	for _, lostReveal: boolean in { true, false } do
		for _, noRoom: boolean in { false, true } do
			local ok: boolean, why: unknown = pcall(trial, lostReveal, noRoom, true, true)
			if not ok then
				table.insert(failures, tostring(why))
			end
		end
		for _, workers: boolean in { false, true } do
			local ok: boolean, why: unknown = pcall(trial, lostReveal, true, false, workers)
			if not ok then
				table.insert(failures, tostring(why))
			end
		end
	end
	return #failures == 0, table.concat(failures, " / ")
end
