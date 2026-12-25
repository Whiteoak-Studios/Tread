--[[
    A slot without a look has no static look entry to carry a cleared
    Invisible bit in the next full hand-in. The worker must forget
    the bit even when no later game call mentions this slot.
--]]

--!strict
local Lockstep = require("../../Fixtures/Server/Lockstep")

local TEAM: number = 7
local TIMEOUT: number = 60

return function (): (boolean, string | nil)
	local side: Lockstep.Side = Lockstep.side({ workers = 2, timeout = TIMEOUT })
	local rig = side.rig
	local target: any = side.characters.Hidden
	local slot: number = target._slot
	local relay: any = rig:require(rig.tread.Server.Relay)
	local world: any = rig:require(rig.tread.Server.Relay.Turn).world
	local codec: any = rig:require(rig.tread.Codec.Block)
	side.characters.Client:setTeam(TEAM)
	target:setTeam(TEAM)
	assert(buffer.readu8(world.lookLives, slot) == 0 and buffer.readu16(world.lookVersions, slot * 2) == 0)
	target:setInvisible(true)
	Lockstep.beat(side, 1)
	target:setInvisible(false)
	side.pool:deliver()
	Lockstep.beat(side, 0)
	if #side.blocks ~= 0 or side.server:stats().relayDropped ~= 1 then
		return false, "A canceled Invisible turn was replayed"
	end

	Lockstep.beat(side, 1)
	side.pool:deliver()
	Lockstep.beat(side, 0)
	if not relay.isSent(side.keys.Client, slot) or #rig:reported("stage") ~= 0 then
		return false, "A cleared Invisible mark survived the worker's full resync"
	end
	for _, bytes: string in side.blocks do
		local block: any = codec.new()
		codec.read(buffer.fromstring(bytes), block)
		for index: number = 1, block.revealCount do
			if block.reveals[index].slot == slot then
				return true, nil
			end
		end
	end
	return false, "The eligible teammate did not receive the owed reveal"
end
