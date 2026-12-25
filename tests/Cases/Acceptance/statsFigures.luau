--[[
    server:stats counts the one body laid beside two live players, one late
    command, the seconds between two reads on a stand-in clock, and the
    largest and p95 of what Volt sent each player and bot in the last second
--]]

--!strict
local Rig = require("../../Fixtures/Server/Rig")

local JOINED: number = 20 -- The player and the bots, enough that the p95 by nearest rank is not the largest
local P95_RANK: number = math.ceil(JOINED * 0.95)
local SETTLE: number = 3 -- Ticks before the first read, the last of them the late command's own
local FIRST_AT: number = 100 -- The stand-in clock at the first read, seconds
local BETWEEN: number = 1.5 -- Seconds it moves before the second
local APART: number = 6 -- Studs between the bodies
local TRIES: number = 50 -- Reads at most, each a moment long against the tenth of a second Volt's count stands still

-- Each key's bytes over the last second as Volt counts them, in rising order
local function counted(network: any, keys: { any }): { number }
	local bytes: { number } = {}
	for _, key: any in keys do
		local sent: number = network.traffic(key)
		table.insert(bytes, sent)
	end

	table.sort(bytes)

	return bytes
end

return function (): (boolean, string | nil)
	-- With no game fields a wire at rest is a whole command
	local rig: Rig.Rig = Rig.new(function (shared: any, _: any)
		shared.fields.command = {}
	end)

	local server: any = rig:start()
	local network: any = rig:require(rig.tread.Network.Server)
	local client: any = rig:require(rig.tread.Network.Client)
	local Command: any = rig:require(rig.tread.Codec.Command)

	local keys: { any } = { rig.mock.players[1] }
	for index: number = 2, JOINED do
		local bot: any = rig.mock:addBot(`Bot{index}`)
		table.insert(keys, bot)
	end

	client.flush()
	rig:deliver()

	server:create(keys[1], rig:at(0, 0))
	server:create(keys[2], rig:at(APART, 0))
	server:create(keys[3], rig:at(-APART, 0)):die(nil)
	rig:tick(SETTLE)

	-- 1) The server's own environment, the one table the test environment gave it, holds the os its clock reads
	local clock: { now: number } = { now = FIRST_AT }
	getfenv(rig.Server.start).os = {
		clock = function (): number
			return clock.now
		end,
	}

	local first: any = server:stats()

	-- 2) A command for the tick that has just run arrives after it
	client.Move.fire(SETTLE, 0, 0, 0, { Command.wire() })
	client.flush()
	rig:deliver()
	rig:tick(1)

	clock.now += BETWEEN
	local second: any = server:stats()

	if first.bodies ~= 1 or second.bodies ~= 1 then
		local players: string = `{second.players} live players`
		return false, `With one body laid beside {players} the reads gave {first.bodies} and {second.bodies} bodies`
	elseif first.late ~= 0 or second.late ~= 1 then
		return false, `The reads before and after one late command gave {first.late} and {second.late} late`
	elseif second.seconds ~= BETWEEN then
		return false, `Two reads {BETWEEN} s apart gave {second.seconds} seconds`
	end

	-- 3) Volt's count is over real time, so a read stands beside it only when it was the same before and after
	for _ = 1, TRIES do
		for index: number, key: any in keys do
			for _ = 1, index do
				network.Shared.fire(key, 0, 0)
			end
		end

		network.flush()

		local bytes: { number } = counted(network, keys)
		local read: any = server:stats()
		if table.concat(counted(network, keys), " ") ~= table.concat(bytes, " ") or bytes[JOINED] == 0 then
			continue
		end

		local largest: number, p95: number = bytes[JOINED], bytes[P95_RANK]
		if read.trafficLargest ~= largest or read.trafficP95 ~= p95 then
			local gave: string = `{read.trafficLargest} B at most and {read.trafficP95} B at p95`
			return false, `The read gave {gave}, where Volt counted {largest} and {p95} over {JOINED} joined`
		end

		return true, nil
	end

	return false, `Volt's count of the last second's traffic moved during each of {TRIES} reads`
end
