--[[
    A dispatch made while the hidden pair shares a team, revoked before
    either worker replies. Forged receipts of the lost sequence must not
    clear the teammate's reveal or create a baseline. A hide lost when a
    second round is rejected stays owed even after another old receipt.
--]]

--!strict
local Lockstep = require("../../Fixtures/Server/Lockstep")

local TEAM: number = 7
local TIMEOUT: number = 60

return function (): (boolean, string | nil)
	local side: Lockstep.Side = Lockstep.side({ workers = 2, timeout = TIMEOUT })
	local rig = side.rig
	local server: any = side.server
	local key: any = side.keys.Client
	local seen: any = side.characters.Seen
	local hidden: any = side.characters.Hidden
	local relay: any = rig:require(rig.tread.Server.Relay)
	local store: any = rig:require(rig.tread.Server.Relay.Store)
	local codec: any = rig:require(rig.tread.Codec.Block)
	local record: any = rig:require(rig.tread.Codec.Record)
	local commands: any = rig:require(rig.tread.Server.Commands)
	local ack: number = 0

	-- Have every recipient claim the same receipt, including the moderator.
	commands.acknowledged = function (): (number, number)
		return ack, 0
	end

	side.characters.Client:setTeam(TEAM)
	seen:setTeam(TEAM)
	hidden:setTeam(TEAM)
	Lockstep.beat(side, 1)
	hidden:setTeam(nil)
	side.pool:deliver()
	Lockstep.beat(side, 0)

	if #side.blocks ~= 0 or store.heard[key] or relay.isSent(key, hidden._slot) or relay.isSent(key, seen._slot) then
		return false, "A revoked team grant still delivered a block, a heard sequence or a sent mark"
	elseif server:stats().relayDropped ~= 1 or relay.counts() ~= 0 then
		return false, "A rejected round counted as completed work"
	elseif #side.Tap.read(buffer.fromstring(side.withheld[1])).blocks ~= 0 then
		return false, "A rejected round reached the withheld tap"
	end

	for _, frames: { string } in side.frames do
		if #side.Tap.read(buffer.fromstring(frames[1])).blocks ~= 0 then
			return false, "A rejected worker block reached a tap"
		end
	end

	for _, host: any in store.hosts do
		if not host.resend or host.sent ~= 0 then
			return false, "A rejected worker was allowed to use its old shadow"
		end
	end

	-- One small block per turn here. A canceled sequence stays spent.
	local function turn(): any
		local before: number = #side.blocks
		Lockstep.beat(side, 1)
		side.pool:deliver()
		Lockstep.beat(side, 0)
		assert(#side.blocks == before + 1)
		local block: any = codec.new()
		local bytes: buffer = buffer.fromstring(side.blocks[#side.blocks])
		codec.read(bytes, block)
		assert(store.stale[key] == nil and store.heard[key] == block.sequence)
		local row: any = { reveals = {}, hides = {}, full = {}, changes = {}, sequence = block.sequence }
		for index: number = 1, block.revealCount do
			row.reveals[block.reveals[index].slot] = true
		end
		for index: number = 1, block.hideCount do
			row.hides[block.hides[index].slot] = true
		end
		for index: number = 1, block.recordCount do
			row.full[record.split(buffer.readu16(bytes, block.records[index]))] = true
		end
		for index: number = 1, block.changeCount do
			row.changes[record.split(buffer.readu16(bytes, block.changeOffsets[index]))] = true
		end
		return row
	end

	ack = 1
	local recovery: any = turn()
	if
		recovery.sequence ~= 2
		or not recovery.reveals[seen._slot]
		or not recovery.full[seen._slot]
		or recovery.reveals[hidden._slot]
		or recovery.full[hidden._slot]
		or recovery.hides[hidden._slot]
		or next(recovery.changes)
		or not relay.isSent(key, seen._slot)
		or relay.isSent(key, hidden._slot)
	then
		return false, "The dropped sequence was reused or credited, or its unsent reveal produced a hide"
	end

	ack = recovery.sequence
	hidden:setTeam(TEAM)
	local granted: any = turn()
	if not granted.reveals[hidden._slot] or not granted.full[hidden._slot] then
		return false, "A current teammate did not recover with a full reveal"
	end

	-- Delay the receipt for this legitimate reveal until its rejected hide has been replaced.
	ack = 0
	hidden:setTeam(nil)
	local prior: number = #side.blocks
	Lockstep.beat(side, 1)
	side.pool:deliver()
	server:occlusionChanged(nil, nil)
	Lockstep.beat(side, 0)
	if #side.blocks ~= prior or store.heard[key] ~= granted.sequence or not relay.isSent(key, hidden._slot) then
		return false, "A result already returned but not yet applied changed the accepted view"
	end

	ack = granted.sequence + 1
	local hiddenAgain: any = turn()
	if
		not hiddenAgain.hides[hidden._slot]
		or hiddenAgain.full[hidden._slot]
		or hiddenAgain.changes[hidden._slot]
		or relay.isSent(key, hidden._slot)
	then
		return false, "A rejected hide was discharged by a stale receipt or sent motion"
	end

	ack = granted.sequence
	local repeated: any = turn()
	if not repeated.hides[hidden._slot] then
		return false, "An old receipt cleared the new hide"
	end
	-- Retry the dropped hide's sequence after the recovery hide, then grant again.
	ack = granted.sequence + 1
	local retry: any = turn()
	if not retry.hides[hidden._slot] then
		return false, "The dropped hide's own sequence discharged a replacement hide"
	end
	ack = retry.sequence
	if turn().hides[hidden._slot] then
		return false, "An accepted receipt failed to clear the hide"
	elseif server:stats().relayDropped ~= 1 or #rig:reported("stage") ~= 0 then
		return false, "The recovered turns reported extra drops or stage failures"
	end

	hidden:setTeam(TEAM)
	ack = granted.sequence
	local fresh: any = turn()
	local nextTurn: any = turn()
	if not fresh.full[hidden._slot] or not nextTurn.reveals[hidden._slot] or not nextTurn.full[hidden._slot] then
		return false, "An old receipt cleared a later reveal of the same slot or promoted a covered base"
	end

	return true, nil
end
