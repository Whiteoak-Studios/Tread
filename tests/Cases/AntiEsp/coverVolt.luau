--[[
    Transport boundary control. A test observer changes the audience after
    fireList but before the stage flushes. Volt 0.1.0 has no retract.
    Keep this reproduction separate from the strict pre-submission fence.
--]]

--!strict
local RidgeRelay = require("../../Fixtures/AntiEsp/RidgeRelay")

return function (): (boolean, string?)
	local s: RidgeRelay.RidgeRelay = RidgeRelay.new()
	local rig = s.rig
	local block: any = rig:require(rig.tread.Codec.Block)
	local anti: any = rig:require(rig.tread.Server.AntiEsp)
	local injected: boolean = false
	s.target:setTeam(7)
	s.watching:setTeam(7)
	local before: number = anti.revision()
	local ports: any = rig:require(rig.tread.Server.Relay.Turn.Store).ports
	local send: (keys: { any }, data: buffer) -> () = ports.send
	ports.send = function (keys: { any }, data: buffer)
		send(keys, data)
		if table.find(keys, s.viewer) and not injected then
			local read: any = block.new()
			block.read(data, read)
			assert(read.revealCount == 1 and read.recordCount == 1 and #s.blocks == 0)
			injected = true
			s.target:setTeam(nil)
			assert(anti.revision() > before)
		end
	end
	rig:tick(1)
	ports.send = send
	assert(injected and #s.blocks == 0)
	rig:deliver()
	assert(#s.blocks == 1)
	local read: any = block.new()
	block.read(s.blocks[1], read)
	assert(read.recordCount == 1 and read.revealCount == 1)
	assert(anti.reason(s.viewer, s.target._slot) ~= "Teammate")
	RidgeRelay.check(s, 0.05, { reason = "Untested", current = 0, past = 0, hides = 1 })
	return true, nil
end
