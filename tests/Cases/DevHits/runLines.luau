--[[
    G7's whole run over a stand-in dev game, fleet, dev scope and fixture:
    it prints its mode line, then each case's line over a short sequence of
    shots, tells the shooter to fire and stop, and joins the lines it passes
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Harness = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")
local Pings = require("../../Fixtures/Connections/Ping")

local HITS: string = "dev/Server/Hits/init.luau"
local PING: number = 0.05 -- Seconds every read of the shooter's ping gives
local BODY: number = 5 -- The slot of the body the shots strike
local OTHER: number = 6 -- The slot of a body another shooter strikes
local SEPARATOR: string = "; " -- Between the run's lines, and between the parts of one

-- What the shooter's view reports of one shot: its wire sequence and the slot it struck, nil for a miss
type Report = { sequence: number, target: number? }

-- One shot the fixture resolved, as its results list it, and whether the shooter fired it
type Resolved = { sequence: number, fired: number, struck: number?, reason: string?, inside: boolean, own: boolean }

-- Each weapon's sequence, by the hotbar slot shoot names: counter 0 both sides struck the body, 1 both missed short, 2
-- the view alone struck it from outside the band, 3's report arrived with no result, 4's result with no report, and
-- another shooter's shot the run leaves out. The Bow's fires nothing back
local REPORTS: { [number]: { Report } } = {
	[1] = {
		{ sequence = 0, target = BODY },
		{ sequence = 1, target = nil },
		{ sequence = 2, target = BODY },
		{ sequence = 3, target = nil },
	},
}

local RESOLVED: { [number]: { Resolved } } = {
	[1] = {
		{ sequence = 0, fired = 100, struck = BODY, inside = true, own = true },
		{ sequence = 1, fired = 101, reason = "range", inside = true, own = true },
		{ sequence = 2, fired = 102, reason = "cap", inside = false, own = true },
		{ sequence = 3, fired = 103, struck = OTHER, inside = true, own = false },
		{ sequence = 4, fired = 104, struck = BODY, inside = true, own = true },
	},
}

-- A case for each weapon, the first firing 3 seconds so its ping is read 3 times, the second 1
local CASES: { any } = {
	{ name = "still", weapon = 1, sprint = false, count = 2, near = 45, far = 105, seconds = 3 },
	{ name = "quiet", weapon = 2, sprint = true, count = 1, near = 330, far = 430, seconds = 1 },
}

local MODE: string = "mode HitAgreement false" -- The stand-in mode line for the run's load and its workers

local LINES: { string } = {
	table.concat({
		"HitAgreement still: ping p50 50 ms over 3 reads",
		"agreement 50.0% of 2 either side hit, 33.3% of 3 paired, 50.0% of 2 the shooter saw hit",
		"1 agreed, 1 client only, 0 server only, 0 other body",
		"server misses cap 1, range 1",
		"1 outside the band, 1 reports and 1 results unpaired",
	}, SEPARATOR),
	table.concat({
		"HitAgreement quiet: ping p50 50 ms over 1 reads",
		"agreement - of 0 either side hit, - of 0 paired, - of 0 the shooter saw hit",
		"0 agreed, 0 client only, 0 server only, 0 other body",
		"server misses none",
		"0 outside the band, 0 reports and 0 results unpaired",
	}, SEPARATOR),
}

local FIRED: string = "1,0,2,0,0" -- Each case's weapon then its stop, and the stop after every case
local BUILT: string = "Hit1,Hit2,Hit1" -- Each case's targets by name

-- Lune's Players has no GetPlayers, so it answers with the Players parented to it, as the engine's does, unless a case
-- before it in the run registered the same answer
pcall(roblox.implementMethod, "Players", "GetPlayers", function (players: any): { any }
	local found: { any } = {}
	for _, child: any in players:GetChildren() do
		if child:IsA("Player") then
			table.insert(found, child)
		end
	end

	return found
end)

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local shared: any = dataModel:GetService("ReplicatedStorage").Shared

	if loaded.require(server.Config.Hits).interval ~= 1 then
		return false, "The case reads the ping once a second, and the config's interval is no longer 1"
	end

	local player: any = roblox.Instance.new("Player")
	player.Name = "Shooter"
	player.Parent = dataModel:GetService("Players")
	Pings[player] = PING

	local testContent: any = roblox.Instance.new("Folder")
	testContent.Name = "TestContent"
	testContent.Parent = dataModel:GetService("Workspace")

	local character: any = { teleport = function (_: any, _: any) end }
	local stranger: any = {} -- Another shooter's character
	local heard: (key: any, sequence: number, target: number?) -> () = function (_: any, _: number, _: number?) end
	local resolved: { any } = {}
	local fired: { string } = {}
	local built: { string } = {}
	local printed: { string } = {}
	local respawned: number = 0

	-- The shooter told to fire: its view's reports reach the server, and the fixture resolves its shots
	local function shoot(_: any, slot: number)
		table.insert(fired, tostring(slot))

		for _, report: Report in REPORTS[slot] or {} do
			heard(player, report.sequence, report.target)
		end

		for _, shot: Resolved in RESOLVED[slot] or {} do
			local struck: number? = shot.struck
			table.insert(resolved, {
				shooter = shot.own and character or stranger,
				sequence = shot.sequence,
				fired = shot.fired,
				strike = struck and { target = { _slot = struck }, zone = "chest" },
				reason = shot.reason,
				inside = shot.inside,
			})
		end
	end

	-- Stand-ins for the dev game, its fleet, the bot runs, the dev scope and the fixture
	local results: { [any]: any } = {
		[server.Game] = {
			get = function (): (any, any, any)
				local getAll = function (): { any }
					return {}
				end

				return { getAll = getAll }, { step = { sprint = 18 }, rates = { simulation = 20 } }, {}
			end,

			characterOf = function (key: any): any
				return key == player and character or nil
			end,

			respawn = function (_: any)
				respawned += 1
			end,
		},

		[server.Bots.Fleet] = {
			start = function () end,

			entries = function (): { any }
				return {}
			end,

			add = function (plan: any): any
				table.insert(built, plan.name)
				return {}
			end,

			clear = function (): { string }
				return {}
			end,
		},

		[server.Bots.Run] = {
			mode = function (load: string, workers: boolean): string
				return `mode {load} {workers}`
			end,
		},

		[server.Fixtures.Shots] = {
			clear = function ()
				table.clear(resolved)
			end,

			results = function (): { any }
				return resolved
			end,
		},

		[shared.Network.Server] = {
			rate = function (_: string, _: number, _: number) end,
			shoot = { fire = shoot },

			shot = {
				on = function (callback: (key: any, sequence: number, target: number?) -> ()): () -> ()
					heard = callback
					return function () end
				end,
			},

			onLeave = function (_: any): () -> ()
				return function () end
			end,
		},
	}

	-- Every wait passes at once, and what the run prints is kept
	local globals: { [string]: any } = {
		task = {
			wait = function (_: number?): number
				return 0
			end,
		},

		print = function (line: string)
			table.insert(printed, line)
		end,
	}

	local Hits: any = Kit.loader(dataModel, { [server.Hits] = HITS }, results, loaded.require, globals)(server.Hits)
	Hits.start()

	local passed: boolean, report: string = Hits.run(CASES)
	local wanted: string = table.concat(LINES, SEPARATOR)
	if not passed or report ~= wanted then
		return false, `The run gave {passed} with "{report}", not true with "{wanted}"`
	end

	local lines: { string } = { MODE, table.unpack(LINES) }
	if table.concat(printed, "\n") ~= table.concat(lines, "\n") then
		return false, `The run printed:\n{table.concat(printed, "\n")}`
	elseif table.concat(fired, ",") ~= FIRED then
		return false, `The shooter was told {table.concat(fired, ",")}, not {FIRED}`
	elseif table.concat(built, ",") ~= BUILT then
		return false, `The run built {table.concat(built, ",")}, not {BUILT}`
	elseif respawned ~= 1 or #testContent:GetChildren() ~= 0 then
		return false, `The run respawned the shooter {respawned} times and left {#testContent:GetChildren()} folders`
	end

	return true, nil
end
