--!strict
-- An acknowledged reveal stays live when the hide has no room. A later
-- cancellation must not consume the only update to the held item.
local Lockstep = require("../../Fixtures/Server/Lockstep")

return function (): (boolean, string?)
	local side: Lockstep.Side = Lockstep.side({ workers = 2, timeout = 60 })
	local rig = side.rig
	local target: any = side.characters.Hidden
	local commands: any = rig:require(rig.tread.Server.Commands)
	local store: any = rig:require(rig.tread.Server.Relay.Store)
	local codec: any = rig:require(rig.tread.Codec.Block)
	local ack = 0
	commands.acknowledged = function (): (number, number)
		return ack, 0
	end
	local function run(reject: boolean)
		Lockstep.beat(side, 1)
		if reject then
			side.server:occlusionChanged(nil, nil)
		end
		side.pool:deliver()
		Lockstep.beat(side, 0)
	end
	side.characters.Client:setTeam(7)
	target:setTeam(7)
	run(false)
	local read: any = codec.new()
	codec.read(buffer.fromstring(side.blocks[#side.blocks]), read)
	ack = read.sequence
	target:setTeam(nil)
	local traffic = store.ports.traffic
	store.ports.traffic = function (): number
		return 1000000000
	end
	run(false)
	store.ports.traffic = traffic
	local count = #side.blocks
	target:setTeam(7)
	target:setHeld({ item = 7 })
	run(true)
	assert(#side.blocks == count and side.server:stats().relayDropped == 1)
	run(false)
	for i = count + 1, #side.blocks do
		codec.read(buffer.fromstring(side.blocks[i]), read)
		for j = 1, read.lookCount do
			local look = read.looks[j]
			if look.slot == target._slot and look.held then
				return true, nil
			end
		end
	end
	return false, "An uncarried hide followed by a rejected restyle lost the held item"
end
