--[[
    A single ordinary motion change followed by several discarded turns.
    Even a stationary pair must get a whole, current record on recovery.
--]]

--!strict
local Lockstep = require("../../Fixtures/Server/Lockstep")

local TEAM: number = 7
local TIMEOUT: number = 60
local STEADY: number = 10
local REJECTED: number = 6

return function (): (boolean, string | nil)
	local side: Lockstep.Side = Lockstep.side({ workers = 2, timeout = TIMEOUT })
	local rig = side.rig
	local target: any = side.characters.Hidden
	local slot: number = target._slot
	local codec: any = rig:require(rig.tread.Codec.Block)
	local record: any = rig:require(rig.tread.Codec.Record)
	local commands: any = rig:require(rig.tread.Server.Commands)
	local ack: number = 0
	commands.acknowledged = function (): (number, number)
		return ack, 0
	end
	side.characters.Client:setTeam(TEAM)
	target:setTeam(TEAM)
	for _ = 1, STEADY do
		Lockstep.beat(side, 1)
		side.pool:deliver()
		Lockstep.beat(side, 0)
		ack = buffer.readu16(buffer.fromstring(side.blocks[#side.blocks]), 0)
	end

	local state: any = side.Characters.stateOf(target)
	state.position += vector.create(0, 0, 1)
	local before: number = #side.blocks
	for _ = 1, REJECTED do
		Lockstep.beat(side, 1)
		side.server:occlusionChanged(nil, nil)
		side.pool:deliver()
		Lockstep.beat(side, 0)
	end
	assert(#side.blocks == before and side.server:stats().relayDropped == REJECTED)

	Lockstep.beat(side, 1)
	side.pool:deliver()
	Lockstep.beat(side, 0)
	assert(#rig:reported("stage") == 0)
	for index: number = before + 1, #side.blocks do
		local bytes: buffer = buffer.fromstring(side.blocks[index])
		local block: any = codec.new()
		codec.read(bytes, block)
		for at: number = 1, block.revealCount do
			assert(block.reveals[at].slot ~= slot)
		end
		for at: number = 1, block.recordCount do
			local offset: number = block.records[at]
			if record.split(buffer.readu16(bytes, offset)) == slot then
				local position: vector = record.readPosition(bytes, offset + 2)
				assert(position.z == 1)
				return true, nil
			end
		end
	end
	return false, "A canceled motion record used up the pair's last update"
end
