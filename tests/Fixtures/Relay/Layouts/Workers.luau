--[[
    The layouts' harness on workers, merged onto the layouts: the relay
    harness loaded over a stand-in pool, for the layouts' runs on workers
    and for the cases that run the relay on its workers
--]]

--!strict
local Workers = {}

local Environment = require("../../../Environment")
local StandIn = require("../StandIn")

local HARNESS: string = "tests/Fixtures/Relay/Harness.luau"
local WIRE: string = "src/Server/Relay/Wire.luau"
local POOL: string = "ReplicatedStorage.Packages.Tread.Server.RelayWorkers.Pool"

--[[
    The relay harness's module in an environment of its own, whose relay
    makes its workers in a stand-in pool: StandIn, or one with its members
    given, kept as made for the harness's workers to find. Beside it, that
    override, whose split counts the most workers a round sent a watcher to
--]]

function Workers.harness(pool: any?): (any, { [string]: any })
	local made: { [string]: any } = { split = 0 }
	local Wire: any = nil
	local hands: { any } = {}
	local watched: { [number]: { [number]: boolean } } = {}

	function made.new(count: number, name: string, remote: any, settings: any): any
		local built: any = (pool or StandIn).new(count, name, remote, settings)
		local send: any = built.send

		-- Each round's workers whose own hand-in carries a watcher
		built.send = function (self: any, worker: number, round: number, shared: buffer, own: buffer)
			Wire = Wire or Environment.load(WIRE)
			for index: number = 1, Wire.readOwn(own, hands) do
				if hands[index].target ~= nil then
					watched[round] = watched[round] or {}
					watched[round][worker] = true
				end
			end

			local workers: number = 0
			for _ in watched[round] or {} do
				workers += 1
			end

			made.split = math.max(made.split, workers)
			send(self, worker, round, shared, own)
		end

		made.made = built

		return built
	end

	return Environment.load(HARNESS, { [POOL] = made }), made
end

return Workers
