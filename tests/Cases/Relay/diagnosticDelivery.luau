--[[
    A moving player through a viewer's soft and hard cuts, a fresh reveal
    and a reveal of the whole view. The same trace runs on stand-in workers
    and in process, with submissions counted once a recipient
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Environment = require("../../Environment")
local StandIn = require("../../Fixtures/Relay/StandIn")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local POOL: string = "ReplicatedStorage.Packages.Tread.Server.RelayWorkers.Pool"
local STEP: vector = vector.create(0.1, 0, 0)
local SOFT: number = 64000 -- The example's soft and hard budgets in bytes a second
local HARD: number = 96000
local TRAFFIC: { number } = { 0, 0, SOFT, HARD, 0, 0, 0, 0, 0, 0 }
local REVEAL: number = 9
local REVEAL_ALL: number = 10
local WORKERS: number = 2
local HIDDEN: number = 4 -- Runs hidden, enough to fill the example's 100 ms reveal history and one older record

-- Three whole records with their reveals and five 6 B changes, once a recipient. Two bots share the player's blocks
local EXPECTED: { [string]: number } = {
	floorPlaced = 4,
	floorCut = 1,
	fillPlaced = 1,
	fillCut = 1,
	forcedReveals = 2,
	realBlocks = 8,
	realReveals = 3,
	realFull = 3,
	realFullBytes = 48,
	realDelta = 5,
	realDeltaBytes = 30,
	realBytes = 171,
	botBlocks = 16,
	botReveals = 6,
	botFull = 6,
	botFullBytes = 96,
	botDelta = 10,
	botDeltaBytes = 60,
	botBytes = 342,
}

-- Runs the trace with the same module state for the harness and the window
local function trace(workers: number?): string?
	local pool: any = {}
	pool.new = function (count: number, name: string, remote: any, settings: any): any
		pool.made = StandIn.new(count, name, remote, settings)

		return pool.made
	end

	local globals: any = Environment.load(GLOBALS, { [POOL] = pool })
	local server: any = globals.game:GetService("ReplicatedStorage").Packages.Tread.Server
	local fixtures: any = globals.game:GetService("ServerScriptService").Fixtures
	local Harness: any = globals.require(fixtures.Relay.Harness)
	local Diagnostics: any = globals.require(server.Diagnostics)
	local Store: any = globals.require(server.Store)
	local Relay: any = Harness.Relay
	local harness: any = Harness.new(false, function (_: any, settings: any)
		settings.relay.past = true
	end, workers)
	local client: any = harness:viewer("Viewer")
	local slot: number = harness:spawn("Player", vector.create(10, 0, 0))
	local player: any = roblox.Instance.new("Player")
	local watcher: { Name: string } = { Name = "Watcher" }

	-- The harness's sends bypass the server's endpoints. Hand the same bytes to the window with two extra recipients
	harness._deliver = function (self: any, keys: { any }, data: buffer)
		local read: any = Store.readBlock
		if read then
			read({ keys[1], player, watcher }, data, false)
		end

		Harness._deliver(self, keys, data)
	end

	Diagnostics.start()
	for run: number, traffic: number in TRAFFIC do
		if run == REVEAL then
			Relay.reveal(slot)
		elseif run == REVEAL_ALL then
			Relay.revealAll(client.viewer.key)
		end

		harness.traffic = traffic
		harness.states[slot].position += STEP
		harness:run()
	end

	local counts: { [string]: number } = Diagnostics.finish()
	for name: string, expected: number in EXPECTED do
		if counts[name] ~= expected then
			return `{name} was {counts[name]}, expected {expected} with {workers or 0} workers`
		end
	end

	local sent: number, cut: number = Relay.counts()
	if sent ~= counts.floorPlaced + counts.fillPlaced or cut ~= counts.floorCut + counts.fillCut then
		return "The floor and fill lists did not sum to the relay's counts"
	elseif Store.readBlock ~= nil then
		return "The window still reads payloads after finish"
	end

	-- A reveal after a hide has a current record and three older ones, each with a byte for its age
	harness:hide(client, slot, true)
	harness:runs(HIDDEN)
	Diagnostics.start()
	harness:hide(client, slot, false)
	harness:run()
	local backfill: any = Diagnostics.finish()
	if backfill.realFull ~= 1 or backfill.realPast ~= 3 or backfill.realPastBytes ~= 51 then
		return "A reveal's past was lost or counted as a current record"
	elseif backfill.botPast ~= 6 or backfill.botPastBytes ~= 102 or backfill.forcedReveals ~= 0 then
		return "A reveal following a hide was forced or its history was lost for a bot"
	end

	if workers then
		local standIn: any = harness.pool
		local dropped: boolean = false
		Diagnostics.start()
		harness.pool = {
			deliver = function ()
				standIn:deliver()
				Relay.drop()
				dropped = true
			end,
		}

		harness.states[slot].position += STEP
		harness:run()
		local lost: any = Diagnostics.finish()
		if not dropped or lost.realBlocks + lost.botBlocks + lost.floorPlaced + lost.fillPlaced > 0 then
			return "The dropped round was absent or contributed records"
		end
	end

	return nil
end

return function (): (boolean, string | nil)
	local why: string? = trace(nil) or trace(WORKERS)

	return why == nil, why
end
