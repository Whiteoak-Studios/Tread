--[[
    Spawns and teleports reject unencodable heights before changing any
    life or pending move. The owner's full height range remains available.
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Rig = require("../../Fixtures/Server/Rig")

local LOW: number = -16384
local HIGH: number = 16384 - 1 / 512
local REFUSED: { number } = { -25009.21875, LOW - 1 / 512, 16384, 16384 - 1 / 1024, 0 / 0, math.huge }

return function (): (boolean, string?)
	local rig: Rig.Rig = Rig.new()
	local server: any = rig:start()
	local owner: any = rig.mock:addBot("Mover")
	local Characters: any = rig:require(rig.tread.Server.Characters)
	local Teleport: any = rig:require(rig.tread.Server.Teleport)
	local Connections: any = rig:require(rig.tread.Server.Connections)
	local OwnerState: any = rig:require(rig.tread.Codec.OwnerState)
	local State: any = rig:require(rig.tread.Step.State)
	local Fields: any = rig:require(rig.tread.Codec.Fields)
	local network: any = rig:require(rig.tread.Network.Server)
	local limits: any = { lean = rig.shared.step.lean, headCone = rig.shared.step.headCone }
	local layout: any = Fields.compile(rig.shared.fields)
	local received: any = State.new()
	local count: number = 0
	network.hooks.beforeSend("Owner", function (key: any, data: buffer): boolean
		if key == owner then
			OwnerState.read(data, 0, buffer.len(data), received, layout, limits)
			count += 1
		end
		return true
	end)

	for _, height: number in REFUSED do
		local at: any = roblox.CFrame.new(0, height, 0)
		if
			pcall(server.create, server, owner, at)
			or pcall(server.createNpc, server, at)
			or pcall(server.createSleeper, server, at, { head = 12 })
		then
			return false, `A body spawned at the unencodable height {height}`
		end
	end
	if #server:getAll() ~= 0 then
		return false, "A refused placement left a slot in use"
	end

	local mover: any = server:create(owner, roblox.CFrame.new(0, LOW, 0))
	mover:setMode("Parked")
	rig:tick(1)
	if count ~= 1 or received.position.y ~= LOW or received.apex ~= LOW or received.groundHeight ~= LOW then
		return false, "A valid negative endpoint did not reach the owner intact"
	end

	local state: any = Characters.stateOf(mover)
	local connection: any = Connections.get(owner)
	local sleeper: any = server:createSleeper(rig:at(12, 0), { head = 12 })
	mover:teleport(roblox.CFrame.new(0, HIGH, 0))
	for _, height: number in REFUSED do
		local at: any = roblox.CFrame.new(0, height, 0)
		if
			pcall(mover.teleport, mover, at)
			or pcall(Teleport.schedule, mover, at, state, connection)
			or pcall(sleeper.moveTo, sleeper, at)
		then
			return false, `A move accepted the unencodable height {height}`
		end
	end

	rig:tick(1)
	if count ~= 2 or received.position.y ~= HIGH or received.apex ~= HIGH or received.groundHeight ~= HIGH then
		return false, "An invalid replacement displaced a valid pending teleport to the high endpoint"
	elseif received.epoch ~= 1 or #rig:reported("stage") ~= 0 then
		return false, "A valid teleport did not complete once without a stage failure"
	end

	return true, nil
end
