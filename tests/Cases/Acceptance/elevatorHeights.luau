--[[
    The dev place's elevator stands at one height on the server and on a
    client that hears its call late, on every tick from the one it hears it
    on, since both run its path from the press
--]]

--!strict
local Handle = require("../../Fixtures/Client/Handle")

local PRESSED: number = 1000 -- The server tick the elevator is called on
local LATE: number = 7 -- Ticks after the press the client hears of it
local CYCLE_TICKS: number = 80 -- The elevator's own cycle, up and down
local PAST: number = 3 -- Ticks compared once the cycle has started over

return function (): (boolean, string | nil)
	local rig: any = Handle.new()
	local Riders: any =
		rig.globals.require(rig.globals.game:GetService("ServerScriptService").Fixtures.Step.RiderParity)
	local Platforms: any = rig.globals.require(rig.tread.Step.Platforms)
	local elevator: number = Riders.elevator
	rig.handshake()

	local server: any = Riders.world()
	local client: any = rig.handle._world
	Platforms.add(server, Riders.elevatorPlatform())
	rig.handle:addPlatform(Riders.elevatorPlatform())
	Platforms.call(server, elevator, PRESSED)

	-- Until it hears of the press, the client's elevator runs its path from no call
	local apart: number = 0
	for tick: number = PRESSED, PRESSED + LATE - 1 do
		if Platforms.at(server, elevator, tick) ~= Platforms.at(client, elevator, tick) then
			apart += 1
		end
	end

	if apart == 0 then
		return false, `The two elevators stood together on all {LATE} ticks before the client heard of the press`
	end

	rig.send("Platform", elevator, PRESSED)

	local heard: number = PRESSED + LATE
	for tick: number = heard, heard + CYCLE_TICKS + PAST - 1 do
		local theirs: vector = Platforms.at(server, elevator, tick)
		local ours: vector = Platforms.at(client, elevator, tick)
		if ours ~= theirs then
			return false, `On tick {tick} the client's elevator stood at {ours}, and the server's at {theirs}`
		end
	end

	return true, nil
end
