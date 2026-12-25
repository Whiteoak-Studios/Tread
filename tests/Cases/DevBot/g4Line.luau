--[[
    G4's line totals the window's records cut, never a percentile, as at
    most that many floor violations, and its upstream reads each key's bytes
    in since its last read over the read's own seconds, a bot's as Volt counts
--]]

--!strict
local Environment = require("../../Environment")
local Rig = require("../../Fixtures/Server/Rig")
local Window = require("../../Fixtures/DevStep/Window")

local Volt = require("@volt")

local LABEL: string = "Bots G5 seed 1"
local HEAD: string = `{LABEL} floors, upstream and stuck: `
local TOGETHER: string = "records cut over the window, floors and fills together, so at most"
local CLIENT: string = "src/Network/Client.luau"
local VOLT: string = "ReplicatedStorage.Packages.Volt"
local DELAY: number = 100 -- Milliseconds of interpolation delay each Move reports
local MOVES: number = 5 -- Moves the bot sends, each over its own flush

-- The upstream's three reads, B a second, which by nearest rank are 1250 at p50 and 1300 at p95 and largest
local UPSTREAM: { number } = { 1200, 1300, 1250 }
local UPSTREAM_PART: string = "upstream B a second p50/p95/largest, real players 1250.000/1300.000/1300.000"

-- What a key has sent on Tread's scope by each read, as Volt's running total, the stand-in each read hands Run
type Totals = { [string]: number }

--[[
    The window's line with its reads of records cut and of real players'
    upstream as given
--]]

local function lineOf(Run: any, cut: { number }?, upstream: { number }?): string
	local taken: any = Window.taken()
	taken.samples.recordsCut = cut
	taken.samples.upstreamBytes = upstream

	return Run.g4Line(LABEL, taken)
end

--[[
    One read of Run.upstream over keys a stand-in total names, with the read's
    stats, and the samples it pushed
--]]

local function read(Run: any, seen: any, totals: Totals, players: { string }, stats: any): any
	local samples: any = {}

	-- A key's running total, the stand-in for Volt's
	Run.upstream(seen, players, { "bot1", "bot2" }, function (key: string): number
		return totals[key]
	end, stats, samples)

	return samples
end

--[[
    The samples' lists, by name, each in one figure
--]]

local function shown(samples: any): string
	local players: { number } = samples.upstreamBytes or {}
	local bots: { number } = samples.botUpstreamBytes or {}

	return `players {table.concat(players, ",")}, bots {table.concat(bots, ",")}`
end

return function (): (boolean, string | nil)
	local Run: any = Window.run()

	-- 1) The reads' 0, 0, 3 and 0 records cut total 3, where their p50 is 0, and reads all 0 total 0
	local cut: string = lineOf(Run, { 0, 0, 3, 0 }, UPSTREAM)
	if string.find(cut, `{HEAD}3 {TOGETHER} 3 floor violations; `, 1, true) ~= 1 then
		return false, `The reads 0, 0, 3 and 0 printed:\n{cut}`
	end

	local none: string = lineOf(Run, { 0, 0, 0, 0 }, UPSTREAM)
	if string.find(none, `{HEAD}0 {TOGETHER} 0 floor violations; `, 1, true) ~= 1 then
		return false, `Reads all 0 printed:\n{none}`
	end

	-- 2) The upstream's reads at p50, p95 and largest
	if not string.find(cut, UPSTREAM_PART, 1, true) then
		return false, `The upstream's reads 1200, 1300 and 1250 printed:\n{cut}`
	end

	-- 3) Seeded with no stats, a read is each key's change since its last over the read's own seconds, here 2, the
	-- largest bot's alone, and a real player first seen at a read only seeds
	local seen: any = {}
	local totals: Totals = { player1 = 1000, bot1 = 500, bot2 = 700 }
	local seeded: any = read(Run, seen, totals, { "player1" }, nil)
	if shown(seeded) ~= "players , bots " then
		return false, `The seed pushed {shown(seeded)}`
	end

	totals = { player1 = 3400, player2 = 5000, bot1 = 1500, bot2 = 1900 }
	local first: any = read(Run, seen, totals, { "player1", "player2" }, { seconds = 2 })
	if shown(first) ~= "players 1200, bots 600" then
		return false, `Over a read of 2 s, player1's 2400 B and the bots' 1000 and 1200 gave {shown(first)}`
	end

	-- A read with no seconds pushes nothing and still keeps every total, so the next counts from it
	totals = { player1 = 3600, player2 = 5100, bot1 = 1600, bot2 = 2000 }
	local still: any = read(Run, seen, totals, { "player1", "player2" }, { seconds = 0 })
	totals = { player1 = 3700, player2 = 5400, bot1 = 1800, bot2 = 2100 }
	local after: any = read(Run, seen, totals, { "player1", "player2" }, { seconds = 1 })
	if shown(still) ~= "players , bots " or shown(after) ~= "players 100,300, bots 200" then
		return false, `A read of 0 s gave {shown(still)} and the read after it {shown(after)}`
	end

	-- 4) Through the server rig, a bot's packets are counted in for it as for a player, as many bytes as its client
	-- sent out
	local rig: Rig.Rig = Rig.new()
	local server: any = rig:start()
	local bot: any = rig.mock:addBot("Sender")
	local transport: any = rig.mock:connectBot(bot)
	local sender: any = Environment.load(CLIENT, {
		[VOLT] = {
			start = function (schema: any): any
				return Volt.start(schema, transport)
			end,
		},
	})

	sender.flush()
	rig:deliver()
	server:create(bot, rig:at(-20, 15))

	local Command: any = rig:require(rig.tread.Codec.Command)
	local Fields: any = rig:require(rig.tread.Codec.Fields)
	local Move: any = rig:require(rig.tread.Codec.Move)
	local layout: any = Fields.compile(rig.shared.fields)
	local limits: any = { lean = rig.shared.step.lean, headCone = rig.shared.step.headCone }
	local count: number = 1 -- Each Move carries its one command
	local acknowledged: number = 0 -- The sender heard no relay block, so it acknowledges none
	local received: number = 0

	for number: number = 1, MOVES do
		local made: any = Command.new()
		made.number = number
		made.fields = { slot = 0, shots = {} }

		local move: any = Move.new()
		Move.encode(move, { made }, count, acknowledged, received, DELAY, layout, limits)
		sender.Move.fire(move.command, move.acknowledged, move.received, move.delay, move.commands)
		sender.flush()
		rig:deliver()
	end

	local into: number = rig:require(rig.tread.Network.Server).stats(bot).bytesIn
	local out: number = sender.stats().bytesOut
	if out == 0 or into ~= out then
		return false, `The bot's client sent {out} B, and the server counted {into} B in for it`
	end

	return true, nil
end
