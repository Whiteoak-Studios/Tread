--[[
    A revoked result can also miss the worker timeout. It must never gain
    receipt credit when the Actor finally runs its old hand-in followed
    by the new one. The time here is the rig's simulated clock.
--]]

--!strict
local Lockstep = require("../../Fixtures/Server/Lockstep")

local TEAM: number = 7
local TIMEOUT: number = 1

return function (): (boolean, string | nil)
	local side: Lockstep.Side = Lockstep.side({ workers = 2, timeout = TIMEOUT })
	local rig = side.rig
	local server: any = side.server
	local relay: any = rig:require(rig.tread.Server.Relay)
	local store: any = rig:require(rig.tread.Server.Store)
	local front: any = rig:require(rig.tread.Server.Relay.Store)
	local codec: any = rig:require(rig.tread.Codec.Block)
	local commands: any = rig:require(rig.tread.Server.Commands)
	local now: number = 0
	store.clock = function (): number
		return now
	end

	side.characters.Client:setTeam(TEAM)
	side.characters.Seen:setTeam(TEAM)
	Lockstep.beat(side, 1)
	server:occlusionChanged(nil, nil)
	now += TIMEOUT
	Lockstep.beat(side, 0)
	if server:stats().relayDropped ~= 1 or #side.blocks ~= 0 or front.out then
		return false, "An authorization timeout missed the drop or counted it twice"
	end

	-- No worker has computed a block yet. Both run their two jobs, in order, on deliver.
	commands.acknowledged = function (): (number, number)
		return 1, 0
	end
	Lockstep.beat(side, 1)
	side.pool:deliver()
	Lockstep.beat(side, 0)
	if #side.blocks ~= 1 or front.heard[side.keys.Client] ~= 2 then
		return false, "An abandoned answer or a recycled sequence made it through"
	end
	local block: any = codec.new()
	codec.read(buffer.fromstring(side.blocks[1]), block)
	local slot: number = side.characters.Seen._slot
	if not relay.isSent(side.keys.Client, slot) or block.changeCount ~= 0 or #rig:reported("stage") ~= 0 then
		return false, "A timed-out sequence received baseline credit or the new turn broke"
	end
	for index: number = 1, block.revealCount do
		if block.reveals[index].slot == slot then
			return true, nil
		end
	end

	return false, "A fabricated receipt cleared a teammate's owed reveal"
end
